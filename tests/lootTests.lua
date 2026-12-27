-- Loot and gear tests: started with --test the game loads its registries, runs these and quits(exit code 1 when any
-- fails). No world is loaded: where code reads the map or the player, a stand-in is put there for the test and taken
-- away after. Covers structure loot bands, drops, sets, trinkets, off hand items(focuses, tomes, shields), rod traits, gear events, echo marks,
-- icons and that every item a recipe, process or loot table names exists
local Structures = require "world_utils.structures"
local Equipments = require "items.equipments"
local Tools = require "items.tools"
local Inventories = require "items.inventories"
local Spell = require "magic.spell"
local GearEvents = require "magic.gearEvents"
local Inventory = require "components.inventory"

local Tests = {}

local passed, failed = 0, {}
local section = ""


local function check(name, cond, detail)
    if cond then
        passed = passed + 1
    else
        table.insert(failed, section .. ": " .. name .. (detail and (" (" .. tostring(detail) .. ")") or ""))
    end
end


local function near(a, b)
    return type(a) == "number" and math.abs(a - b) < 1e-6
end


local function savedCore(core)
    -- An Automaton Core as a save brings it back, in a controller of its own
    local controller = map:newBlock("ManaController", core.controller.mx, core.controller.my)
    controller:load(core.controller:saveData())
    return controller.cores[core.index]
end


local function screenChanges(player, core, change)
    -- A joined player's controller screen changed a core: change(its data). True when the host took it
    local ScreenSync = require "network.screenSync"
    local controller = core.controller
    local own, base, wanted = ScreenSync.ownOf(player), ScreenSync.contentsOf(controller), ScreenSync.contentsOf(controller)
    change(wanted.cores[core.index], wanted)
    return ScreenSync.take(player, {own = own, base = own, block = {x = controller.mx, y = controller.my, base = base, contents = wanted}})
end


local function with(globals, f)
    -- Runs f with some globals swapped for stand-ins, puts them back even when f fails
    -- A stand-in player is also the only player of the list and the local one, like the game's player(see entities/players)
    local Players = require "entities.players"
    local saved, savedLocal, savedAll = {}, Players.localPlayer, Players.all
    for k, v in pairs(globals) do
        saved[k] = rawget(_G, k)     -- rawget: reading the old global player stops the game(see main.lua)
        _G[k] = v
    end
    if globals.player ~= nil then
        Players.localPlayer = globals.player
        Players.all = {globals.player}
    end
    local ok, err = pcall(f)
    for k in pairs(globals) do
        _G[k] = saved[k]
    end
    Players.localPlayer, Players.all = savedLocal, savedAll
    if not ok then
        check("ran without an error", false, err)
    end
end


local function equipment(items)
    -- An equipment table wearing these items(slot name -> item name), every other slot empty
    local equip = {}
    for i, slot in ipairs(ARMOR_SLOTS) do equip[slot.name] = false end
    for i, slot in ipairs(ACCESSORY_SLOTS) do equip[slot.name] = false end
    equip.mainHand, equip.offHand = false, false
    for slot, item in pairs(items) do
        equip[slot] = type(item) == "table" and item or {item = item, count = 1}
    end
    return equip
end


local function cast(mods, form, params)
    -- The params a spell of this form ends up with after these modifiers(Spell.applyMods)
    local castParams = {}
    for k, v in pairs(params) do castParams[k] = v end
    Spell.applyMods(castParams, form, {combatStats = {spellMods = mods}})
    return castParams
end


local function exists(name)
    return name ~= nil and ITEM_REGISTRY[name] ~= nil
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.registry()
    section = "registry"
    for i, r in ipairs(RECIPE_REGISTRY) do
        check("recipe output " .. tostring(r.output), exists(r.output))
        if r.station then check("station " .. r.station .. " for " .. r.output, exists(r.station)) end
        for j, input in ipairs(r.inputs) do
            if input.item then
                check("input " .. input.item .. " of " .. r.output, exists(input.item))
            else
                local members = 0
                for name, item in pairs(ITEM_REGISTRY) do
                    if item.group == input.group then members = members + 1 end
                end
                check("group " .. input.group .. " of " .. r.output .. " has items", members > 0)
            end
        end
    end
    for i, p in ipairs(PROCESS_REGISTRY) do
        check("process " .. p.input.item .. " -> " .. p.output.item, exists(p.input.item) and exists(p.output.item) and exists(p.station))
        check("process " .. p.output.item .. " takes time", type(p.time) == "number" and p.time > 0)
    end
    -- Recipes come from the items, so the crafting list sorts them itself: every one listed, tiers going up
    local Crafting = require "items.crafting"
    local everyStation = {}
    for i, r in ipairs(RECIPE_REGISTRY) do
        if r.station then everyStation[r.station] = true end
    end
    local list = Crafting.available(everyStation)
    check("every recipe in the crafting list", #list == #RECIPE_REGISTRY)
    local ordered = true
    for i = 2, #list do
        local a, b = list[i - 1], list[i]
        if a.tier > b.tier or (a.tier == b.tier and a.category > b.category) then ordered = false end
    end
    check("crafting list by tier then category", ordered)
    -- Ores and enemies placed in the biomes by what they say(see placeInBiomes): each one real, ores in a fixed order
    for name, biome in pairs(BIOME_REGISTRY) do
        for i, o in ipairs(biome.ores or {}) do
            check(name .. " ore " .. o.block, BLOCK_REGISTRY[o.block] ~= nil and (i == 1 or (biome.ores[i - 1].order or math.huge) <= (o.order or math.huge)))
        end
        for i, e in ipairs(biome.spawns or {}) do
            check(name .. " spawns " .. e.entity, ENTITY_REGISTRY[e.entity] ~= nil and (e.where == "surface" or e.where == "cave"))
        end
    end
    check("caves have ores and spawns", #(BIOME_REGISTRY.Caves.ores or {}) > 0 and #(BIOME_REGISTRY.Caves.spawns or {}) > 0)
    -- A mod's broken spawn or ore entry is reported and left out, the game still starts(placeInBiomes again on copies)
    local saved = {}
    for name, biome in pairs(BIOME_REGISTRY) do saved[name] = {ores = biome.ores, spawns = biome.spawns}; biome.ores, biome.spawns = nil, nil end
    local errorsBefore = #MOD_ERRORS
    ENTITY_REGISTRY.TestBadSpawner = {spawns = {{biome = "Plains", weight = 3}, {biome = "Plains", weight = 1, time = "night"}}}
    BLOCK_REGISTRY.TestBadOre = {generates = {{biome = "Plains", threshold = 0.5}, {biome = "Plains", minDepth = 3}}}
    local placed, why = pcall(placeInBiomes)
    check("a broken mod spawn or ore doesnt stop the game", placed, tostring(why))
    check("they are reported", #MOD_ERRORS == errorsBefore + 3, #MOD_ERRORS - errorsBefore)
    local ore
    for i, o in ipairs(BIOME_REGISTRY.Plains.ores or {}) do if o.block == "TestBadOre" then ore = o end end
    check("an ore without minDepth starts at the top", ore ~= nil and ore.minDepth == 0)
    ENTITY_REGISTRY.TestBadSpawner, BLOCK_REGISTRY.TestBadOre = nil, nil
    for i = #MOD_ERRORS, errorsBefore + 1, -1 do table.remove(MOD_ERRORS, i) end
    for name, biome in pairs(BIOME_REGISTRY) do biome.ores, biome.spawns = saved[name].ores, saved[name].spawns end

    -- An ore stays where it is when another ore(a mod's) comes before it in the list: its noise is seeded by its name
    local Generator = require("world_utils.generator")
    local alone = {{block = "CopperOre", minDepth = 0, threshold = 0.6}}
    local after = {{block = "TestModOre", minDepth = 0, threshold = 2}, {block = "CopperOre", minDepth = 0, threshold = 0.6}}
    local same, hits = true, 0
    for tx = 0, 39 do
        for ty = 0, 39 do
            local a, b = Generator.ore(tx, ty, 10, 1234, alone), Generator.ore(tx, ty, 10, 1234, after)
            same = same and a == b
            hits = hits + (a ~= nil and 1 or 0)
        end
    end
    check("an ore doesnt move when another comes before it", same and hits > 0, hits)

    -- A mod's picture wins over the game's, the last mod's over the others'(findArt)
    local savedMods = MODS
    love.filesystem.createDirectory("testArtA/art/icons")
    love.filesystem.createDirectory("testArtB/art/icons")
    love.filesystem.write("testArtA/art/icons/testArt.png", "x")
    love.filesystem.write("testArtB/art/icons/testArt.png", "x")
    MODS = {{name = "a", path = "testArtA/"}, {name = "b", path = "testArtB/"}}
    check("the last mod's picture wins", findArt("icons/testArt.png") == "testArtB/art/icons/testArt.png", findArt("icons/testArt.png"))
    local gameSkin = findArt("skins/player.png")
    check("without a mod's picture the game's is used", gameSkin == ART_FOLDER .. "skins/player.png", gameSkin)
    MODS = savedMods
    for _, path in ipairs({"testArtA/art/icons/testArt.png", "testArtB/art/icons/testArt.png", "testArtA/art/icons", "testArtB/art/icons", "testArtA/art", "testArtB/art", "testArtA", "testArtB"}) do
        love.filesystem.remove(path)
    end

    -- Registering an item again replaces its recipes(a mod changing a game item), gear stacks to 1 by default
    local function countFor(list, field, name)
        local n = 0
        for i, r in ipairs(list) do if (field == "output" and r.output or r.output.item) == name then n = n + 1 end end
        return n
    end
    local oldItem, oldRecipes, oldProcesses = ITEM_REGISTRY.CopperBar, {}, {}
    for i, r in ipairs(RECIPE_REGISTRY) do oldRecipes[i] = r end
    for i, p in ipairs(PROCESS_REGISTRY) do oldProcesses[i] = p end
    registerItem("CopperBar", {icon = oldItem.icon, recipes = {{station = "Forge", inputs = {{item = "Stone", count = 1}}, time = 1}}})
    check("a mod's CopperBar replaces the game's smelting", countFor(PROCESS_REGISTRY, "process", "CopperBar") == 1)
    local ids = true
    for i, r in ipairs(RECIPE_REGISTRY) do ids = ids and r.id == i end
    check("recipe ids stay in order", ids)
    ITEM_REGISTRY.CopperBar = oldItem
    for i = #RECIPE_REGISTRY, 1, -1 do RECIPE_REGISTRY[i] = nil end
    for i, r in ipairs(oldRecipes) do RECIPE_REGISTRY[i] = r; r.id = i end
    for i = #PROCESS_REGISTRY, 1, -1 do PROCESS_REGISTRY[i] = nil end
    for i, p in ipairs(oldProcesses) do PROCESS_REGISTRY[i] = p end
    registerItem("TestModTrinket", {trinket = true, icon = "core"})
    check("a mod trinket stacks to 1 by default", require("items.items").maxStack("TestModTrinket") == 1)
    ITEM_REGISTRY.TestModTrinket = nil
    -- A mod item whose icon has no picture(a typo) draws the "?" instead of crashing every screen
    registerItem("TestTypoIcon", {icon = "noSuchIcon"})
    local drew, drawWhy = pcall(require("items.items").drawIcon, "TestTypoIcon", 0, 0, 32)
    check("an item with a missing icon draws without crashing", drew, tostring(drawWhy))
    ITEM_REGISTRY.TestTypoIcon = nil
    -- Tool kinds say everything about themselves(see Tools.KINDS): a socket, a bench spot per part, a hold style
    local Tools = require "items.tools"
    for kind, def in pairs(Tools.KINDS) do
        local item = ITEM_REGISTRY[kind]
        check(kind .. " kind complete", item ~= nil and item.hold == def.hold and #def.sockets == #def.parts
            and #def.bench.spots == #def.parts and (def.hold == "wand" or def.hold == "staff"))
    end
    -- Art is found in the mods or the game's art(see findArt), a missing picture is nil
    check("art found", findArt("skins/player.png") ~= nil and findArt("skins/noSuchSkin.png") == nil)
    -- A wand part can be a file of its own over the tools sheet(see ToolLook ownSprites)
    check("tools sheet loads with its own sprites", findArt("tools/WoodenCore.png") ~= nil
        and pcall(require("animations.toolLook").image))
    -- Fuel and binding are item fields, not names(see items/processing and items/scrolls)
    local Processing = require "items.processing"
    check("wood burns", Processing.fuel("OakWood") == WOOD_FUEL and Processing.fuel("Stone") == nil)
    check("blank scrolls bind", ITEM_REGISTRY.BlankScroll.bindsInto == "BoundScroll" and ITEM_REGISTRY.BoundScroll.boundSpell)
    -- Every block that opens a panel names one that loads and draws(see CharacterScreen:blockPanel)
    for name, block in pairs(BLOCK_REGISTRY) do
        if type(block) == "table" and block.panel ~= nil then
            local ok, panel = pcall(require, block.panel)
            check(name .. " panel " .. block.panel, ok and type(panel) == "table" and panel.new ~= nil and panel.update ~= nil)
        end
    end
    for name, class in pairs(ENTITY_REGISTRY) do
        if type(class) == "table" then
            for j, entry in ipairs(rawget(class, "loot") or {}) do
                check(name .. " drops " .. tostring(entry.item), exists(entry.item))
            end
            for j, item in ipairs(rawget(class, "lootChoice") or {}) do
                check(name .. " drops " .. item, exists(item))
            end
        end
    end
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        local loot = def.loot or {}
        local bands = (loot[1] ~= nil and loot[1].levels == nil) and {{always = loot}} or loot
        for j, band in ipairs(bands) do
            for k, e in ipairs(band.always or {}) do
                check(def.name .. " chest " .. tostring(e[1]), exists(e[1]))
            end
            for k, pool in ipairs(band.pools or {}) do
                for m, e in ipairs(pool) do
                    check(def.name .. " pool " .. tostring(e[1]), exists(e[1]))
                end
            end
        end
    end
    -- Every icon an item names is on the item sheet, inside the image
    local sw, sh = ITEM_SHEET:getDimensions()
    for name, item in pairs(ITEM_REGISTRY) do
        if item.icon ~= nil then
            local quad = ITEM_TILES[item.icon]
            check("icon " .. item.icon .. " of " .. name, quad ~= nil)
            if quad then
                local x, y, w, h = quad:getViewport()
                check("icon " .. item.icon .. " inside the sheet", x + w <= sw and y + h <= sh, x + w .. " > " .. sw)
            end
        end
    end
end


-- ----------------------------------------------------------------------------------------------------------------
local function fillMany(def, level, n)
    -- Fills n chests of a structure at a level: counts by item, and the chests themselves
    local counts, chests = {}, {}
    local realLevel = Structures.level
    Structures.level = function() return level end
    for i = 1, n do
        local chest = {inventory = Inventory(60)}
        Structures.fillChest({id = def.name .. ":" .. i, def = def}, chest, i)
        local items = {}
        for _, s in pairs(chest.inventory.slots) do
            if s then items[s.item] = (items[s.item] or 0) + s.count end
        end
        for item in pairs(items) do counts[item] = (counts[item] or 0) + 1 end
        chests[i] = items
    end
    Structures.level = realLevel
    return counts, chests
end


local function structure(name)
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        if def.name == name then return def end
    end
end


function Tests.chests()
    section = "chests"
    with({map = {seed = 4242, center = {x = 0, y = 0}}}, function()
        local N = 1500
        local camp, tower = structure("RuinedCamp"), structure("MageTower")

        local near1 = fillMany(camp, 1, N)
        check("camp level 1 never has a Copper Core", near1.CopperCore == nil)
        check("camp level 1 never has iron", near1.IronBar == nil)
        check("camp level 1 always has torches", near1.Torch == N)
        local share = (near1.CopperMote or 0) / N
        check("camp level 1 Copper Mote about 15%", share > 0.11 and share < 0.19, share)
        -- Nothing near spawn may skip the forge: no iron, and no core that digs it
        local early = {}
        for _, def in ipairs({camp, structure("SlimePit")}) do
            for level = 1, 3 do
                for item in pairs((fillMany(def, level, N))) do
                    local part = ITEM_REGISTRY[item].part
                    if item:find("Iron") or (part and (part.digCap or 0) > 15) then table.insert(early, item) end
                end
            end
        end
        check("no early chest opens iron", #early == 0, table.concat(early, " "))
        local pit = structure("SlimePit").blueprint
        local stands = false
        for y, row in ipairs(pit) do
            local x = row:find("C", 1, true)
            stands = stands or (x ~= nil and pit[y + 1]:sub(x, x):find("[So]") ~= nil)
        end
        check("the pit's chest stands on its floor", stands)
        check("every pit has gel", fillMany(structure("SlimePit"), 1, N).SlimeGel == N)

        -- A biome's own loot only in that biome
        local function inBiome(biome, item)
            local n = 0
            for i = 1, 300 do
                local chest = {inventory = Inventory(60)}
                local realLevel = Structures.level
                Structures.level = function() return 1 end
                Structures.fillChest({id = "Camp:" .. i, def = camp, biome = biome}, chest, 1)
                Structures.level = realLevel
                for _, s in pairs(chest.inventory.slots) do
                    if s and s.item == item then n = n + 1 end
                end
            end
            return n
        end
        check("desert camps have cinders", inBiome("Desert", "Cinder") > 100)
        check("snow camps dont", inBiome("Snow", "Cinder") == 0 and inBiome("Snow", "RimeShard") > 100)
        check("plains camps have neither", inBiome("Plains", "Cinder") == 0 and near1.RimeShard == nil)

        local far = fillMany(camp, 6, N)
        local core = (far.CopperCore or 0) / N
        check("camp level 6 Copper Core about 18%", core > 0.14 and core < 0.22, core)
        check("camp level 6 always copper bars", far.CopperBar == N)

        local parts = {IronCore = true, IronMote = true, GoldMote = true}
        local accessories = {GlassLens = true, Prism = true, EmberFocus = true, LancerFocus = true, ArcaneFocus = true,
            ScholarsLens = true, StillwaterPendant = true, TwinSigil = true}
        for _, level in ipairs({1, 6}) do
            local _, chests = fillMany(tower, level, N)
            local wrong = 0
            for i, items in ipairs(chests) do
                local p, a = 0, 0
                for item in pairs(items) do
                    if parts[item] then p = p + 1 end
                    if accessories[item] then a = a + 1 end
                end
                if p ~= 1 or a < 1 then wrong = wrong + 1 end
            end
            check("tower level " .. level .. " always one part and an accessory", wrong == 0, wrong .. " chests")
        end

        -- The same chest of the same structure always rolls the same
        local _, a = fillMany(camp, 3, 20)
        local _, b = fillMany(camp, 3, 20)
        local same = true
        for i = 1, 20 do
            for item, count in pairs(a[i]) do
                if b[i][item] ~= count then same = false end
            end
        end
        check("a chest always rolls the same loot", same)

        -- Bands and the old format
        check("no band past the last one", Structures.lootBand({{levels = {1, 2}, always = {}}}, 3) == nil)
        local flat = Structures.lootBand({{"Torch", 1, 1}}, 50)
        check("a flat list is one band for every level", flat ~= nil and flat.always[1][1] == "Torch")
        local _, flatChests = fillMany({name = "Flat", loot = {{"Torch", 2, 2}}}, 9, 3)
        check("a flat list still fills chests", flatChests[1].Torch == 2)
    end)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.drops()
    section = "drops"
    local function drops(name, item)
        for i, e in ipairs(ENTITY_REGISTRY[name].loot or {}) do
            if e.item == item then return e end
        end
    end
    check("Scorched Zombie drops Cinder", drops("ScorchedZombie", "Cinder") ~= nil)
    check("Frostbitten Zombie drops Rime Shard", drops("FrostbittenZombie", "RimeShard") ~= nil)
    check("Rotting Zombie drops Blight Shard", drops("RottingZombie", "BlightShard") ~= nil)
    check("elemental zombies still drop flesh", drops("RottingZombie", "RottenFlesh") ~= nil)
    check("plain zombies drop only flesh", #ENTITY_REGISTRY.Zombie.loot == 1 and drops("Zombie", "RottenFlesh") ~= nil)
    check("bats drop wings", drops("Bat", "BatWing") ~= nil)
    check("mages drop arcane dust", drops("ApprenticeMage", "ArcaneDust") ~= nil)
    check("mages sometimes drop a blank scroll", drops("ApprenticeMage", "BlankScroll") ~= nil)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.sets()
    section = "sets"
    local base = {speed = 1, damage = 1, radius = 1}
    local two = Equipments.casting(equipment({head = "BoneHelmet", chest = "BoneChestplate"}))
    local p = cast(two.spells, "Bullet", base)
    check("2 bone pieces: bullets 10% faster", near(p.speed, 1.1), p.speed)
    check("2 bone pieces: 5% more damage", near(p.damage, 1.05), p.damage)
    check("2 bone pieces: no bigger bullets", near(p.radius, 1), p.radius)

    local four = Equipments.casting(equipment({head = "BoneHelmet", chest = "BoneChestplate", legs = "BoneLeggings", feet = "BoneBoots"}))
    p = cast(four.spells, "Bullet", base)
    check("4 bone pieces: 20% faster in all", near(p.speed, 1.2), p.speed)
    check("4 bone pieces: 10% more damage in all", near(p.damage, 1.1), p.damage)
    check("4 bone pieces: bullets 25% bigger", near(p.radius, 1.25), p.radius)
    local laser = cast(four.spells, "Laser", {damage = 1})
    check("bone bonuses dont touch lasers", near(laser.damage, 1), laser.damage)
    check("bone armor gives swiftness", Equipments.stats(equipment({chest = "BoneChestplate"})).swiftness == 2)
    check("bone armor has no crit", four.critChance == 0 or four.critChance == nil, four.critChance)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.accessories()
    section = "accessories"
    local function mods(item)
        return Equipments.casting(equipment({trinket1 = item})).spells
    end
    local function focus(item)
        return Equipments.casting(equipment({offHand = item}))
    end

    local p = cast(mods("GelRing"), "Bullet", {bounces = 0})
    check("Gel Ring: bullets bounce once", p.bounces == 1, p.bounces)
    p = cast(mods("GelRing"), "Laser", {bounces = 0})
    check("Gel Ring: lasers dont", p.bounces == 0)

    p = cast(mods("CinderCharm"), "Bullet", {burnDps = 4})
    check("Cinder Charm: burns 15% hotter", near(p.burnDps, 4.6), p.burnDps)
    p = cast(mods("CinderCharm"), "Bullet", {burnDps = 0})
    check("Cinder Charm: nothing without fire", p.burnDps == 0)
    p = cast(mods("RimeCharm"), "Bullet", {frostSlow = 0.4, frostTime = 3})
    check("Rime Charm: frost 30% longer", near(p.frostTime, 3.9), p.frostTime)
    p = cast(mods("RimeCharm"), "Bullet", {frostSlow = 0, frostTime = 3})
    check("Rime Charm: nothing without frost", near(p.frostTime, 3))
    p = cast(mods("BlightCharm"), "Bullet", {poisonDps = 2, poisonMax = 3})
    check("Blight Charm: one more poison stack", p.poisonMax == 4, p.poisonMax)
    p = cast(mods("BlightCharm"), "Bullet", {poisonDps = 0, poisonMax = 3})
    check("Blight Charm: nothing without poison", p.poisonMax == 3)

    local resist = Equipments.resistances(equipment({trinket1 = "CinderCharm", trinket2 = "RimeCharm"}))
    check("charm resistances add up", resist.Fire == 15 and resist.Frost == 15)
    check("Blight Charm resists poison", Equipments.resistances(equipment({trinket1 = "BlightCharm"})).Poison == 15)

    local siphon = focus("SiphonFocus")
    check("Siphon Focus: -4 mana regen", siphon.manaRegen == -4, siphon.manaRegen)
    check("Siphon Focus: mana on hit", #siphon.events.hit == 1 and siphon.events.hit[1].mana == 2)
    check("Ghoul Charm: heal on kill", #Equipments.casting(equipment({trinket1 = "GhoulCharm"})).events.kill == 1)
    check("Thorn Charm: thorns when hurt", #Equipments.casting(equipment({trinket1 = "ThornCharm"})).events.hurt == 1)
    check("Echo Charm: echo sight", Equipments.has(equipment({trinket2 = "EchoCharm"}), "echoSight"))
    check("no echo sight without it", not Equipments.has(equipment({trinket2 = "GelRing"}), "echoSight"))
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.offHand()
    section = "off hand"
    local function wand(rod) return Tools.build("Wand", {rod or "OakRod", "WoodenCore", "WoodenMote"}) end
    local staff = Tools.build("Staff", {"LargeOakRod", "WoodenCore", "WoodenCore", "WoodenMote"})
    local function fits(slot, item, worn)
        return (Equipments.fits(slot, type(item) == "table" and item or {item = item, count = 1}, equipment(worn or {})))
    end
    check("no focus slot anymore", (function()
        for i, slot in ipairs(ACCESSORY_SLOTS) do if slot.name == "focus" then return false end end
        return true end)())
    for _, item in ipairs({"SiphonFocus", "WardingTome", "WoodenShield"}) do
        check(item .. " goes in the off hand next to a wand", fits("offHand", item, {mainHand = wand()}))
        check(item .. " goes in the off hand with empty hands", fits("offHand", item))
        check(item .. " not next to a staff", not fits("offHand", item, {mainHand = staff}))
        check(item .. " not in the main hand", not fits("mainHand", item))
        check(item .. " not in a trinket slot", not fits("trinket1", item))
    end
    check("a staff needs the off hand empty", not fits("mainHand", staff, {offHand = "WoodenShield"}))
    check("a second wand still fits", fits("offHand", wand("PineRod"), {mainHand = wand()}))
    -- A wand left alone in the off hand still gives its share(the bare hands cast, the wand adds to them)
    local lone = Tools.effect(equipment({offHand = wand()}))
    local both = Tools.effect(equipment({mainHand = wand()}))
    check("a lone off hand wand keeps its dig cap", lone.digCap == both.digCap, lone.digCap)
    check("a lone off hand wand gives its share", lone.damage ~= 1 or lone.manaRegen ~= 0, lone.damage)
    check("trinkets dont go in the off hand", not fits("offHand", "GelRing", {mainHand = wand()}))

    -- Shields: defense, max HP, regen and block through the real combat stats
    local function player(worn)
        local stats = {}
        for i, stat in ipairs(require("components.stats.levels").STATS) do stats[stat] = 0 end
        local p = setmetatable({stats = stats, equipment = equipment(worn),
            hpBar = {currentHP = BASE_HP, maxHP = BASE_HP, baseMaxHP = BASE_HP, baseRegen = 0, regen = 0},
            manaBar = {currentMana = 100, maxMana = 100, baseMaxMana = BASE_MANA, baseManaRegen = BASE_MANA_REGEN, manaRegen = 1},
            movement = {maxSpeed = 1, baseMaxSpeed = 1, jumpHeight = 1, baseJumpHeight = 1},
            selfBuff = function() return 1 end, selfHit = function() end,
            body = {getWorldCenter = function() return 0, 0 end}}, {__index = require("entities.player")})
        p.combatStats = require("components.stats.combatStats")(p)
        return p
    end
    local shielded = player({offHand = "CopperShield"})
    check("Copper Shield +20 max HP", shielded.hpBar.maxHP == BASE_HP + 20, shielded.hpBar.maxHP)
    check("Copper Shield +0.3 HP regen", near(shielded.hpBar.regen, 0.3), shielded.hpBar.regen)
    check("Copper Shield 8% block", near(shielded.combatStats.blockChance, 0.08))
    check("Copper Shield defense 4", shielded.combatStats.defense == 4, shielded.combatStats.defense)
    check("no block without a shield", player({}).combatStats.blockChance == 0)

    -- Blocking: a roll under the chance stops the whole hit
    local realRandom = love.math.random
    local Popups = require "world_utils.popups"
    local realAdd, shown = Popups.add, {}
    Popups.add = function(text) table.insert(shown, text) end
    love.math.random = function() return 0 end
    local hp = shielded.hpBar.currentHP
    local attacker = {}
    shielded:damage(30, nil, nil, attacker)
    check("a blocked hit does no damage", shielded.hpBar.currentHP == hp)
    check("a blocked hit shows Blocked", #shown == 1 and shown[1] == "Blocked", shown[1])
    shielded:damage(5, nil, "Poison")
    check("a poison or burn tick(no one hitting) is never blocked", shielded.hpBar.currentHP < hp and #shown == 1, #shown)
    hp = shielded.hpBar.currentHP
    love.math.random = function() return 0.99 end
    shielded:damage(30, nil, nil, attacker)
    check("an unblocked hit lands", shielded.hpBar.currentHP < hp)
    check("an unblocked hit shows nothing", #shown == 1)
    love.math.random = realRandom
    Popups.add = realAdd

    -- The mana shield: fills from mana after the delay, takes hits before the HP
    local warded = player({offHand = "WardingTome"})
    check("the tome gives a mana shield", warded.combatStats.manaShield ~= nil and warded.combatStats.manaShield.max == 25)
    warded:updateShield(0)
    check("the shield starts empty", warded.shield.current == 0)
    for i = 1, 40 do warded:updateShield(0.1) end
    check("it fills to 25 in 4 seconds", near(warded.shield.current, 25), warded.shield.current)
    check("filling took 25 mana", near(warded.manaBar.currentMana, 75), warded.manaBar.currentMana)
    warded:damage(10)
    check("a hit drains the shield first", near(warded.shield.current, 15) and warded.hpBar.currentHP == BASE_HP, warded.shield.current)
    warded:damage(20)
    check("past the shield it reaches the HP", warded.shield.current == 0 and near(warded.hpBar.currentHP, BASE_HP - 5), warded.hpBar.currentHP)
    warded:updateShield(1)
    check("no refill right after a hit", warded.shield.current == 0)
    warded:updateShield(1.5)
    warded:updateShield(0.5)
    check("it refills after the delay", warded.shield.current > 0, warded.shield.current)
    warded.manaBar.currentMana = 1
    warded.shield.current = 0
    warded:updateShield(1)
    check("no mana, no more shield", near(warded.shield.current, 1) and near(warded.manaBar.currentMana, 0), warded.shield.current)
    warded.combatStats.manaShield = nil
    warded:updateShield(0.1)
    check("taking the tome off takes the shield", warded.shield == nil)

    local _, none = Equipments.fromData({})
    check("nothing left over from a new save", #none == 0)
    -- A piece that doesnt fit its slot anymore goes back to the bag instead of being lost
    local _, back1 = Equipments.fromData({mainHand = staff, offHand = {item = "EmberFocus", count = 1}})
    check("a focus saved next to a staff goes back to the bag", #back1 == 1 and back1[1].item == "EmberFocus")
    local _, back2 = Equipments.fromData({trinket1 = {item = "GelRing", count = 1}, trinket2 = {item = "GelRing", count = 1}})
    check("a second of the same trinket goes back to the bag", #back2 == 1 and back2[1].item == "GelRing")
    local _, gone = Equipments.fromData({trinket1 = {item = "RemovedModItem", count = 1}})
    check("a piece that doesnt exist anymore is left out", #gone == 0)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.rods()
    section = "rods"
    local function hands(main, off)
        return Tools.effect(equipment({mainHand = main, offHand = off or false}))
    end
    local function wand(rod) return Tools.build("Wand", {rod, "WoodenCore", "WoodenMote"}) end
    local function staff(rod) return Tools.build("Staff", {rod, "WoodenCore", "WoodenCore", "WoodenMote"}) end

    for _, rod in ipairs({"OakRod", "PineRod", "CactusRod"}) do
        check(rod .. " makes a wand", wand(rod) ~= nil)
        check("Large" .. rod .. " makes a staff", staff("Large" .. rod) ~= nil)
    end
    check("oak wand +15% damage", near(hands(wand("OakRod")).damage, TOOL_KINDS.Wand.damage * 1.15), hands(wand("OakRod")).damage)
    check("oak staff +32% damage", near(hands(staff("LargeOakRod")).damage, TOOL_KINDS.Staff.damage * 1.3225), hands(staff("LargeOakRod")).damage)
    check("pine wand adds no damage", near(hands(wand("PineRod")).damage, TOOL_KINDS.Wand.damage))

    local p = cast(hands(wand("PineRod")).spells, "Bullet", {speed = 1})
    check("pine wand bullets 15% faster", near(p.speed, 1.15), p.speed)
    p = cast(hands(staff("LargePineRod")).spells, "Bullet", {speed = 1})
    check("pine staff bullets 32% faster", near(p.speed, 1.3225), p.speed)
    p = cast(hands(wand("CactusRod")).spells, "Bullet", {pierce = 0})
    check("cactus wand pierce +1", p.pierce == 1, p.pierce)
    p = cast(hands(staff("LargeCactusRod")).spells, "Bullet", {pierce = 0})
    check("cactus staff pierce +2", p.pierce == 2, p.pierce)
    p = cast(hands(wand("OakRod"), wand("PineRod")).spells, "Bullet", {speed = 1})
    check("an off hand pine wand adds no speed", near(p.speed, 1), p.speed)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.events()
    section = "events"
    local Player = require "entities.player"
    local Entity = require "entities.entity"
    local Levels = require "components.stats.levels"
    local function wearer(item, hp)
        return setmetatable({combatStats = {gearEvents = Equipments.casting(equipment({trinket1 = item})).events},
            hpBar = {currentHP = hp or 50, maxHP = 100}, manaBar = {currentMana = 10, maxMana = 100},
            body = {getWorldCenter = function() return 0, 0 end},   -- Kills with no known source go to the nearest player
            damageReduction = function() return 0 end, selfHit = function() end}, {__index = Player})
    end

    -- Ghoul Charm: an enemy dying the usual way heals the player
    local realGain = Levels.gain
    Levels.gain = function() end
    with({player = wearer("GhoulCharm", 50)}, function()
        local enemy = setmetatable({hpBar = {currentHP = 3, maxHP = 3}, xpReward = 1, level = 1,
            damageReduction = function() return 0 end, selfHit = function() end, die = function() end}, {__index = Entity})
        enemy:damage(10)
        check("Ghoul Charm heals 5 on a kill", player.hpBar.currentHP == 55, player.hpBar.currentHP)
        local alive = setmetatable({hpBar = {currentHP = 30, maxHP = 30}, xpReward = 1, level = 1,
            damageReduction = function() return 0 end, selfHit = function() end, die = function() end}, {__index = Entity})
        alive:damage(10)
        check("no heal when the enemy lives", player.hpBar.currentHP == 55)
        -- Who killed it: an enemy's spell killing another enemy isnt the player's kill, an automaton's is
        local function victim()
            return setmetatable({hpBar = {currentHP = 3, maxHP = 3}, xpReward = 1, level = 1,
                damageReduction = function() return 0 end, selfHit = function() end, die = function() end}, {__index = Entity})
        end
        victim():damage(10, nil, nil, {})
        check("a kill by another enemy isnt the player's", player.hpBar.currentHP == 55, player.hpBar.currentHP)
        victim():damage(10, nil, nil, player)
        check("the player's own kill counts", player.hpBar.currentHP == 60, player.hpBar.currentHP)
        victim():damage(10, nil, nil, {alliedWithPlayer = true})
        check("an automaton's kill counts as the player's", player.hpBar.currentHP == 65, player.hpBar.currentHP)
    end)
    Levels.gain = realGain

    -- Thorn Charm: half of what was taken goes back to the source
    local hits = {}
    local thorny = wearer("ThornCharm", 100)
    thorny.damageReduction = function() return 0.2 end
    thorny:damage(10, nil, nil, {damage = function(self, d) table.insert(hits, d) end})
    check("Thorn Charm returns half of what was taken", #hits == 1 and near(hits[1], 4), hits[1])
    thorny:damage(10)
    check("no source, no thorns", #hits == 1)

    -- Siphon Focus: mana on a hit, then the cooldown
    local siphon = setmetatable({combatStats = {gearEvents = Equipments.casting(equipment({offHand = "SiphonFocus"})).events},
        hpBar = {currentHP = 50, maxHP = 100}, manaBar = {currentMana = 10, maxMana = 100}}, {__index = Player})
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("Siphon Focus gives 2 mana on a hit", siphon.manaBar.currentMana == 12, siphon.manaBar.currentMana)
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("Siphon Focus waits for its cooldown", siphon.manaBar.currentMana == 12)
    siphon.manaBar.currentMana = 99
    siphon.gearCooldowns = nil
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("mana caps at max", siphon.manaBar.currentMana == 100)

    -- A spell hitting what is already dying(a second bullet in the same frame) isnt a hit for the gear, the killing one is
    local Form = require "forms.form"
    local function spellBy(caster) return {damageFor = function() return 5 end, digReach = function() return 1 end, player = caster} end
    local function target(dying) return {type = "Enemy", dying = dying, damage = function(self) self.dying = self.dying or 0 end} end
    with({spells = {trigger = function() end}}, function()
        siphon.manaBar.currentMana, siphon.gearCooldowns = 10, nil
        Form.hit(spellBy(siphon), target(0))
        check("hitting a dying enemy gives no Siphon mana", siphon.manaBar.currentMana == 10, siphon.manaBar.currentMana)
        Form.hit(spellBy(siphon), target(nil))
        check("the hit that kills still does", siphon.manaBar.currentMana == 12, siphon.manaBar.currentMana)
    end)
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.echo()
    section = "echo"
    local Enemies = require "entities.enemies"
    local Lighting = require "world_utils.lighting"
    local function body(x) return {getWorldCenter = function() return x, 0 end, isDestroyed = function() return false end} end
    local light = {}
    local realAt, realCircle = Lighting.at, love.graphics.circle
    local marks = 0
    Lighting.at = function(x) local v = light[x] or 0 return v, v, v end
    love.graphics.circle = function(mode) if mode == "fill" then marks = marks + 1 end end
    local equip = equipment({})
    local stats = {strength = 0, intelligence = 0, wisdom = 0, concentration = 0, swiftness = 0, constitution = 0}
    local wearer = {equipment = equip, stats = stats, body = body(0), isDead = function() return false end,
        hpBar = {currentHP = 10, maxHP = 10, regen = 0}, manaBar = {currentMana = 10, maxMana = 10}, movement = {},
        selfBuff = function() return 1 end, statuses = {}}
    local combatStats = require "components.stats.combatStats"
    wearer.combatStats = combatStats(wearer)
    with({player = wearer}, function()
        local list = Enemies:new()
        list.enemies = {{body = body(5 * TILE_SIZE)}, {body = body(8 * TILE_SIZE)}, {body = body(40 * TILE_SIZE)},
            {body = body(3 * TILE_SIZE), dying = true}}
        light[8 * TILE_SIZE] = 1
        list:drawEcho()
        check("no marks without the charm", marks == 0)
        equip.trinket1 = {item = "EchoCharm", count = 1}
        wearer.combatStats = combatStats(wearer)        -- Putting gear on recomputes the stats(see Entity:update)
        list:drawEcho()
        check("only near enemies in the dark are marked", marks == 1, marks)
    end)
    Lighting.at, love.graphics.circle = realAt, realCircle
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.poses()
    -- A full cast pose owns the arms: the walk swing(or a jump, which walks too) never adds onto the aim
    section = "poses"
    local Humanoid = require "animations.humanoid"
    local Player = require "entities.player"
    local Tools = require "items.tools"
    local wand = Tools.build("Wand", {"OakRod", "WoodenCore", "CopperMote"})
    for _, setup in ipairs({{"wand", {mainHand = wand}}, {"wand and shield", {mainHand = wand, offHand = {item = "WoodenShield", count = 1}}}}) do
        local fake = setmetatable({direction = "right", equipment = setup[2], height = PLAYER_HEIGHT}, {__index = Player})
        fake.anim, fake.handLength = Humanoid.build(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_SKIN)
        fake.walkCycle = 1
        local transformer = fake.anim.actor:GetTransformer()
        transformer:SetTransform("player", Humanoid.walk(fake.anim, 1, PLAYER_WALK.right).animation)
        transformer:SetPower("player", 1)
        transformer:GetVariables("player").time = 0.25      -- Mid swing, the arms 45 degrees out
        Player.castSetup(fake)
        Humanoid.face(fake.anim, "right")
        fake.castPower = 0
        Player.updateHeld(fake)
        Player.castAt(fake, 1, 0)
        Player.updateHeld(fake)
        fake.anim.actor:Update(0)
        local arms = transformer.TransformLocal
        check("Cast owns the main arm over the walk(" .. setup[1] .. ")",
            near(arms.right_hand.rotation, fake.castPose.right_hand.rotation),
            arms.right_hand.rotation .. " vs " .. fake.castPose.right_hand.rotation)
        check("Cast owns the off arm over the walk(" .. setup[1] .. ")",
            near(arms.left_hand.rotation, fake.castPose.left_hand.rotation) and
            near(arms.left_forearm.rotation, fake.castPose.left_forearm.rotation),
            arms.left_hand.rotation .. " vs " .. fake.castPose.left_hand.rotation)
    end
end


function Tests.origins()
    -- Spells start at the tip of what the hands hold: further out for a wand, further still for a staff, between two
    -- wands for two, and between the bare hands for none
    section = "origins"
    local Humanoid = require "animations.humanoid"
    local Player = require "entities.player"
    local Tools = require "items.tools"
    local wand = Tools.build("Wand", {"OakRod", "WoodenCore", "CopperMote"})
    local staff = Tools.build("Staff", {"LargeOakRod", "WoodenCore", "WoodenCore", "CopperMote"})
    local function reach(equipment)
        local fake = setmetatable({direction = "", equipment = equipment, height = PLAYER_HEIGHT,
            body = {getWorldCenter = function() return 0, 0 end}}, {__index = Player})
        fake.anim, fake.handLength = Humanoid.build(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_SKIN)
        Player.castSetup(fake)
        Humanoid.face(fake.anim, "right")
        fake.castPower = 0
        Player.updateHeld(fake)
        local x, y = Player.castOrigin(fake, 1, 0)
        return x, fake.handLength, y - Humanoid.rootY(fake.anim, 0, PLAYER_HEIGHT)
    end
    local bare, hand, bareY = reach({})
    local one, _, oneY = reach({mainHand = wand})
    local two, _, twoY = reach({mainHand = wand, offHand = wand})
    local staffX, _, staffY = reach({mainHand = staff})
    local shield = reach({mainHand = wand, offHand = {item = "WoodenShield", count = 1}})
    check("Bare hands start between the hands", near(bare, hand * math.cos(CAST_HAND_SPREAD)) and near(bareY, 0), bare)
    check("A wand starts past the hand", one > hand + 1, one .. " vs hand " .. hand)
    check("A lone wand points straight at the aim", near(oneY, 0), oneY)
    -- Two wands spread evenly to both sides: on the aim line, a little short of one wand straight out
    check("Two wands start between their tips", near(two, one * math.cos(CAST_HAND_SPREAD)) and near(twoY, 0), twoY)
    check("A staff starts further out than a wand, straight on", staffX > one and near(staffY, 0), staffX)
    check("A shield doesnt move a wand's start", near(shield, one), shield)
end


function Tests.toolLook()
    -- Wands and staves are put together from their parts' sprites: every part has a sprite(its own or its kind's),
    -- the sockets place the cores past the grip, the mote circles them, and a built tool draws its own icon
    section = "tool look"
    local ToolLook = require "animations.toolLook"
    local Tools = require "items.tools"
    for name, item in pairs(ITEM_REGISTRY) do
        if item.part ~= nil then
            check(name .. " has a sprite", ToolLook.sprite(name) ~= nil or ToolLook.sprite(item.part.kind) ~= nil)
        end
    end
    local wand = ToolLook.pieces(Tools.build("Wand", {"OakRod", "GoldCore", "IronMote"}))
    check("A wand is its core under its rod, then its mote", wand ~= nil and #wand == 3 and wand[1].sprite == "GoldCore"
        and wand[2].sprite == "OakRod" and wand[3].sprite == "IronMote")
    check("A wand's core sits past the grip and its mote circles it", wand ~= nil and wand[1].x > 0
        and wand[3].orbit ~= nil and wand[3].orbit.x == wand[1].x and wand[3].orbit.y == wand[1].y)
    local staff = ToolLook.pieces(Tools.build("Staff", {"LargePineRod", "WoodenCore", "SlimeCore", "GoldMote"}))
    check("A staff shows both its cores and its mote circles between them", staff ~= nil and #staff == 4
        and staff[2].sprite == "SlimeCore" and staff[2].x > staff[1].x and staff[3].sprite == "LargePineRod"
        and staff[4].orbit.x == (staff[1].x + staff[2].x) / 2)
    -- Around the orbit: in front of the rod half the way, behind it the other half, never further than the ring
    local fronts, inRing = 0, true
    for k = 0, 7 do
        local x, y, front = ToolLook.orbit(wand[3], k * math.pi / 4 + 0.1)
        local o = wand[3].orbit
        inRing = inRing and math.abs(x - o.x) <= o.along + 1e-6 and math.abs(y - o.y) <= o.across + 1e-6
        fronts = fronts + (front and 1 or 0)
    end
    check("A mote goes in front of its rod half the way round", fronts == 4, fronts)
    check("A mote stays on its ring", inRing)
    check("A plain wand stack has no pieces", ToolLook.pieces({item = "Wand", count = 1}) == nil)
    local Items = require "items.items"
    local canvas = love.graphics.newCanvas(64, 64)
    love.graphics.setCanvas(canvas)
    local ok = pcall(Items.drawIcon, "Wand", 0, 0, 48, Tools.build("Wand", {"CactusRod", "CopperCore", "GoldMote"}))
    love.graphics.setCanvas()
    check("A built wand draws its icon from its parts", ok)
    -- Off hand items are one sprite each from the same sheet, held upright, a tome shut while walking
    for name, item in pairs(ITEM_REGISTRY) do
        if item.offHand ~= nil then
            local piece = ToolLook.offHand(name)
            check(name .. " has a held sprite", piece ~= nil and piece.upright and ToolLook.sprite(piece.sprite) ~= nil)
            love.graphics.setCanvas(canvas)
            local drawn = pcall(Items.drawIcon, name, 0, 0, 48)
            love.graphics.setCanvas()
            check(name .. " draws its icon from its sprite", drawn)
        end
    end
    local tome = ToolLook.offHand("WardingTome")
    check("A tome has its own open and shut pictures", tome ~= nil and tome.sprite == "WardingTome"
        and tome.alt.tomeClosed ~= nil and tome.alt.tomeClosed.sprite == "WardingTomeClosed")
    check("Only tomes have a shut picture", next(ToolLook.offHand("IronShield").alt) == nil)
    check("A wand isnt an off hand item", ToolLook.offHand("Wand") == nil)
    -- Armor rides on the bones it covers: put on when equipped, taken off when not, only when it changed
    local Humanoid = require "animations.humanoid"
    local body = Humanoid.build(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_SKIN)
    Humanoid.face(body, "right")
    local worn = {head = {item = "IronHelmet", count = 1}, chest = {item = "CopperChestplate", count = 1},
        legs = {item = "BoneLeggings", count = 1}, feet = {item = "BoneBoots", count = 1}}
    Humanoid.showEquipment(body, worn, HELD_POSES.walk)
    local on = body.actor.Attachments
    check("A helmet is on the head", on.head.armor_head ~= nil)
    check("A chestplate covers the torso and both shoulders", on.torso.armor_chest ~= nil
        and on.right_hand.armor_chest ~= nil and on.left_hand.armor_chest ~= nil)
    check("Leggings and boots are both on each leg", on.right_leg.armor_legs ~= nil and on.left_leg.armor_feet ~= nil)
    for _, material in ipairs({"bone", "copper", "iron"}) do
        check("The " .. material .. " armor sheet exists", love.filesystem.getInfo("assets/art32/armor/" .. material .. ".png") ~= nil)
    end
    worn.head = nil
    Humanoid.showEquipment(body, worn, HELD_POSES.walk)
    check("Taking the helmet off takes it off the head", on.head.armor_head == nil and on.torso.armor_chest ~= nil)
end


function Tests.graph()
    section = "item graph"
    local ok, data = pcall(require("tools.lootGraph.dump").data)
    check("the export runs", ok, data)
    if ok then
        for _, name in ipairs({"BoneChestplate", "GelRing", "CinderCharm", "RimeCharm", "BlightCharm", "GhoulCharm",
                "ThornCharm", "EchoCharm", "SiphonFocus", "ArcaneInk", "CactusRod", "WardingTome", "ArcaneTome", "WoodenShield",
                "CopperShield", "IronShield"}) do
            local item = data.items[name]
            check(name .. " is in the graph with an icon and tooltip", item ~= nil and item.icon ~= nil and item.tooltip ~= nil)
        end
        -- Plain materials have no tooltip in the game, only an icon
        for _, name in ipairs({"BatWing", "ArcaneDust", "BlightShard", "CuredFlesh"}) do
            check(name .. " is in the graph with an icon", data.items[name] ~= nil and data.items[name].icon ~= nil)
        end
    end
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.shiftClick()
    -- Shift+click in the inventory(see CharacterScreen:shiftClick): gear goes on, else the hotbar and the rest trade,
    -- with a station open its slots come first
    section = "shift click"
    local CharacterScreen = require "ui.characterScreen"
    local owner = {inventory = Inventory(), equipment = equipment({}), x = 0, y = 0}
    local screen = setmetatable({owner = owner, panels = {}}, {__index = CharacterScreen})
    local slots = owner.inventory.slots
    local back = HOTBAR_SIZE + 1        -- The first slot after the hotbar
    local function put(index, item, count) slots[index] = {item = item, count = count or 1} end

    put(back, "CopperHelmet")
    screen:shiftClick(owner.inventory, back)
    check("armor goes on", owner.equipment.head and owner.equipment.head.item == "CopperHelmet" and not slots[back])
    put(back, "IronHelmet")
    screen:shiftClick(owner.inventory, back)
    check("armor swaps in place", owner.equipment.head.item == "IronHelmet" and slots[back] and slots[back].item == "CopperHelmet")
    put(back + 1, "GlassLens")
    put(back + 2, "Prism")
    screen:shiftClick(owner.inventory, back + 1)
    screen:shiftClick(owner.inventory, back + 2)
    check("trinkets fill both slots", owner.equipment.trinket1.item == "GlassLens" and owner.equipment.trinket2.item == "Prism")
    slots[back + 1] = Tools.build("Wand", {"OakRod", "WoodenCore", "WoodenMote"})
    slots[back + 2] = Tools.build("Wand", {"PineRod", "WoodenCore", "WoodenMote"})
    screen:shiftClick(owner.inventory, back + 1)
    screen:shiftClick(owner.inventory, back + 2)
    check("wands fill the main hand then the off hand", owner.equipment.mainHand and owner.equipment.offHand
        and owner.equipment.mainHand.data.parts[1] == "OakRod" and owner.equipment.offHand.data.parts[1] == "PineRod")

    put(back + 3, "Stone", 20)
    screen:shiftClick(owner.inventory, back + 3)
    check("not gear goes to the hotbar", not slots[back + 3] and slots[1] and slots[1].item == "Stone")
    screen:shiftClick(owner.inventory, 1)
    check("and back out of it", not slots[1] and Inventories.count(owner.inventory, "Stone") == 20)

    -- A Forge open: ore to its input, wood to its fuel, what it cant use moves like before
    -- Just its slots(a real one needs a map), the class gives its info and panel
    local forge = setmetatable({name = "Forge", input = false, fuel = false, output = false}, {__index = BLOCK_REGISTRY.Forge})
    screen.block = forge
    for i = 1, owner.inventory.size do slots[i] = false end
    put(back, "CopperOre", 9)
    put(back + 1, "OakWood", 5)
    put(back + 2, "Stone", 3)
    screen:shiftClick(owner.inventory, back)
    screen:shiftClick(owner.inventory, back + 1)
    screen:shiftClick(owner.inventory, back + 2)
    check("ore goes in the forge", forge.input and forge.input.count == 9 and not slots[back])
    check("wood goes in the fuel", forge.fuel and forge.fuel.item == "OakWood" and not slots[back + 1])
    check("what the forge cant use stays with the player", Inventories.count(owner.inventory, "Stone") == 3)
    screen.block = nil

    -- An item from a mod that was removed: a station's slots drop it when loading, the screens dont crash on one
    local gone = {item = "RemovedModItem", count = 4}
    local loaded = setmetatable({name = "Forge"}, {__index = BLOCK_REGISTRY.Forge})
    loaded:load({input = gone, fuel = {item = "OakWood", count = 3}, output = false})
    check("a station drops an item that doesnt exist anymore", loaded.input == false and loaded.fuel and loaded.fuel.count == 3)
    local desk = setmetatable({name = "ScribesDesk"}, {__index = BLOCK_REGISTRY.ScribesDesk})
    desk:load({slot = gone})
    check("so does the Scribe's Desk", desk.slot == false)
    local ok1, moved1 = pcall(function() return require("ui.arcanePanel").shiftIn({}, {arcane = require("items.arcaneTables").new()}, gone) end)
    check("shift-clicking a missing item at the Arcane Table doesnt crash", ok1 and moved1 == 0, tostring(moved1))
    local ok2, moved2 = pcall(function() return require("ui.scribePanel").shiftIn({}, {slot = false}, gone) end)
    check("nor at the Scribe's Desk", ok2 and (moved2 or 0) == 0, tostring(moved2))

    -- A wand shift-clicked at an Arcane Table that has parts in it stays put with a hint, it isnt equipped instead
    local ArcaneTables = require "items.arcaneTables"
    local tableBlock = setmetatable({name = "ArcaneTable", arcane = ArcaneTables.new()}, {__index = BLOCK_REGISTRY.ArcaneTable})
    tableBlock.arcane.inputs[1] = {item = "OakRod", count = 1}
    screen.block = tableBlock
    for i = 1, owner.inventory.size do slots[i] = false end
    owner.equipment.mainHand = false
    local busyWand = Tools.build("Wand", {"PineRod", "WoodenCore", "WoodenMote"})
    slots[back] = busyWand
    screen:shiftClick(owner.inventory, back)
    check("a wand at a busy Arcane Table isnt equipped", not owner.equipment.mainHand and slots[back] == busyWand)
    screen.block = nil

    -- Crafting checks the station is still in reach itself(the list is only rebuilt a few times a second)
    local Crafting = require "items.crafting"
    local recipe
    for i, r in ipairs(RECIPE_REGISTRY) do
        if r.station == "Forge" and r.output == "CopperBoots" then recipe = r end
    end
    local crafter = {inventory = require("components.inventory")(INVENTORY_SIZE), body = {getWorldCenter = function() return 0, 0 end}}
    Inventories.add(crafter.inventory, "CopperBar", 20)
    local realStations, realSources = Crafting.nearbyStations, Crafting.sources
    Crafting.sources = function(p) return {p.inventory} end
    Crafting.nearbyStations = function() return {} end
    check("a station recipe isnt made away from the station", recipe ~= nil and Crafting.craft(crafter, recipe, 1) == 0)
    Crafting.nearbyStations = function() return {Forge = true} end
    check("and is made next to it", recipe ~= nil and Crafting.craft(crafter, recipe, 1) == 1)
    Crafting.nearbyStations, Crafting.sources = realStations, realSources
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.enemyArmor()
    section = "enemy armor"
    local Zombie = require "entities.zombie"
    local Skeleton = ENTITY_REGISTRY.SkeletonArcher
    check("skeletons wear Bone armor", Skeleton.wears ~= nil and Skeleton.wears.set == "Bone")
    -- Rolling: every piece at chance 1, none at chance 0(no body to show it on here)
    local function enemy(chance, drop)
        return setmetatable({wears = {set = "Bone", chance = chance, drop = drop}}, {__index = Zombie})
    end
    local full = enemy(1, 1)
    full:rollArmor()
    local worn = 0
    for i, slot in ipairs(ARMOR_SLOTS) do if full.equipment[slot.name] then worn = worn + 1 end end
    check("at chance 1 it wears every piece", worn == #ARMOR_SLOTS, worn)
    local bare = enemy(0, 1)
    bare:rollArmor()
    local none = true
    for i, slot in ipairs(ARMOR_SLOTS) do if bare.equipment[slot.name] then none = false end end
    check("at chance 0 it wears nothing", none)
    check("worn armor gives defense", Equipments.defense(full.equipment) > 0, Equipments.defense(full.equipment))
    local unknown = setmetatable({wears = {set = "NoSuchSet", chance = 1}}, {__index = Zombie})
    unknown:rollArmor()
    check("an armor set that doesnt exist does nothing", unknown.equipment == nil)
    -- Dropping: each worn piece with the drop chance, after the loot table
    local dropped = {}
    with({map = {drops = {spawn = function(self, item) table.insert(dropped, item) end}}}, function()
        full.loot, full.body = {}, {getWorldCenter = function() return 0, 0 end}
        full:dropLoot()
    end)
    check("every worn piece drops at drop chance 1", #dropped == #ARMOR_SLOTS, #dropped)
    -- A saved guard keeps what it wore
    local saved = enemy(0, 0)
    saved.hpBar = {currentHP = 1, maxHP = 1}
    saved:load({equipment = {head = {item = "BoneHelmet", count = 1}}})
    check("a loaded guard keeps its armor", saved.equipment and saved.equipment.head and saved.equipment.head.item == "BoneHelmet")
end


function Tests.enemyTools()
    section = "enemy tools"
    -- Mages hold wands and staves by level(see Zombie:rollTool, Tools.roll)
    local Zombie = require "entities.zombie"
    local Tools = require "items.tools"
    local Levels = require "components.stats.levels"
    local Players = require "entities.players"
    local Mage = ENTITY_REGISTRY.ApprenticeMage
    local function has(list, name)
        for i, each in ipairs(list) do if each == name then return true end end
        return false
    end
    for level = 1, 40 do
        for kind in pairs(Tools.KINDS) do
            local stack = Tools.roll(kind, level)
            if not (stack and Tools.isValid(stack)) then
                check("every level can build a " .. kind, false, level)
            end
        end
    end
    check("low levels have wooden cores, not gold", has(Tools.partPool("core", 2), "WoodenCore") and not has(Tools.partPool("core", 2), "GoldCore"))
    check("high levels have gold cores, not wooden", has(Tools.partPool("core", 20), "GoldCore") and not has(Tools.partPool("core", 20), "WoodenCore"))
    check("enemies never get a slime core", not has(Tools.partPool("core", 10), "SlimeCore"))

    local gear = {chance = 0.4, perLevel = 0.1, max = 0.8}
    check("the chance grows with the level", Zombie.gearChance(gear, 1) == 0.4 and math.abs(Zombie.gearChance(gear, 3) - 0.6) < 1e-9)
    check("up to its most", Zombie.gearChance(gear, 50) == 0.8)

    initVars()
    local px, py = Players.localPlayer.body:getPosition()
    local function mageAt(level, chance)
        local mage = Mage:new(px + 200, py)
        Levels.setLevel(mage, level, mage.build)
        mage.holds = {tools = Mage.holds.tools, chance = chance, drop = 1}
        mage:rollGear()
        return mage
    end
    local function complexity(mage) return mage.spells[1]:getParams().complexity end
    local low = mageAt(MAGE_WAND_LEVEL - 1, 1)
    check("no wand before its level", not (low.equipment and low.equipment.mainHand))
    local bare = mageAt(16, 0)
    check("at chance 0 it holds nothing", not (bare.equipment and bare.equipment.mainHand))
    local staves, wands = 0, 0
    local early = 0
    for i = 1, 30 do
        local a, b = mageAt(16, 1), mageAt(MAGE_STAFF_LEVEL - 1, 1)
        if a.equipment.mainHand.item == "Staff" then staves = staves + 1 else wands = wands + 1 end
        if b.equipment.mainHand.item == "Staff" then early = early + 1 end
        a:destroy()
        b:destroy()
    end
    check("a high level holds either", staves > 0 and wands > 0, staves)
    check("no staff before its level", early == 0, early)

    local armed = mageAt(16, 0)
    armed:setGear({mainHand = Tools.build("Staff", {"LargeOakRod", "GoldCore", "GoldCore", "GoldMote"})})
    check("better cores put more runes in its spell", complexity(armed) > complexity(bare))
    local wooden = mageAt(16, 0)
    wooden:setGear({mainHand = Tools.build("Wand", {"OakRod", "WoodenCore", "WoodenMote"})})
    check("a wooden core adds none", complexity(wooden) == complexity(bare))
    for i, mage in ipairs({armed, wooden, bare}) do mage:update(0) end
    check("it can cast its spell", armed.spells[1]:canCast(armed) == true)
    check("a staff makes it hit harder", armed.spells[1]:getDamage(armed) > bare.spells[1]:getDamage(bare))

    -- Saved and across the network it is the same tool
    local copied = Mage:new(px + 260, py)
    copied:applyNetState(armed:netState())
    check("a joined computer's copy holds the same", copied.equipment.mainHand and copied.equipment.mainHand.item == "Staff"
        and copied.equipment.mainHand.data.parts[2] == "GoldCore")
    copied:applyNetState(bare:netState())
    check("and nothing when the host's has nothing", not copied.equipment.mainHand)
    map.enemies:addEnemy(armed)
    local saved = nil
    for i, data in ipairs(saveEntities()) do if data.name == "ApprenticeMage" then saved = data end end
    local loaded = Mage:new(px + 300, py)
    loaded:load(saved)
    check("a saved guard keeps its staff", loaded.equipment.mainHand and loaded.equipment.mainHand.data.parts[2] == "GoldCore")
    check("and its spell", complexity(loaded) == complexity(armed))

    -- Its circle shows on a copy, builds on there and goes when the cast ends
    local EnemyCasting = require "magic.enemyCasting"
    local MagicCircle = require "magic.magicCircle"
    armed.casting = {spell = armed.spells[1], timeline = MagicCircle.timeline(armed.spells[1], 0.4, 0.2), clock = 0.1, ring = 0.4, rune = 0.2}
    copied:applyNetState(armed:netState())
    check("a copy shows the circle being built", copied.casting ~= nil and math.abs(copied.casting.timeline.total - armed.casting.timeline.total) < 1e-6)
    EnemyCasting.remoteUpdate(copied, 0.05)
    check("and builds it on", copied.casting and math.abs(copied.casting.clock - 0.15) < 1e-6)
    armed.casting = nil
    copied:applyNetState(armed:netState())
    check("until the cast ends", copied.casting == nil)

    local dropped = {}
    armed.loot, armed.holds = {}, {tools = Mage.holds.tools, drop = 1}
    with({map = {drops = {spawn = function(self, item, count, x, y, popped, delay, data) table.insert(dropped, {item = item, data = data}) end}}}, function()
        armed:dropLoot()
    end)
    check("its staff drops with its parts", #dropped == 1 and dropped[1].item == "Staff" and dropped[1].data.parts[2] == "GoldCore")
    initVars()
end


function Tests.golem()
    section = "golem"
    -- The Magma Golem and its lair(see entities/magmaGolem, structures/golemLair)
    local Structures = require "world_utils.structures"
    local Statuses = require "magic.statuses"
    local Elements = require "magic.elements"
    local Players = require "entities.players"
    local Tools = require "items.tools"
    local Golem = ENTITY_REGISTRY.MagmaGolem

    initVars()
    -- The core: the only one that digs arcanite, and no enemy carries it
    local hardest, best = 0, 0
    for name, item in pairs(ITEM_REGISTRY) do
        if item.part and item.part.kind == "core" and #(item.recipes or {}) > 0 then best = math.max(best, item.part.digCap) end
    end
    hardest = BLOCK_REGISTRY.ArcaniteOre:new(0, 0, TILE_SIZE, TILE_SIZE).damageThreshold
    check("no core that is made digs arcanite, the Magmatic Core does", best < hardest and ITEM_REGISTRY.MagmaticCore.part.digCap > hardest, best .. " / " .. hardest)
    local carried = false
    for level = 1, 60 do
        for i, name in ipairs(Tools.partPool("core", level)) do carried = carried or name == "MagmaticCore" end
    end
    check("no enemy carries it", not carried)
    check("Fire is a boss rune", Structures.bossRunes().Fire == true)

    -- The lair: in the deep layer, near anywhere, whole
    local found = Structures.nearest("GolemLair", 0)
    check("a lair is near the start", found ~= nil and math.abs(found.tx) < 2 * GOLEM_LAIR_CELL, found and found.tx)
    check("it is in the deep layer", found.depth >= DEEP_DEPTH + 8)
    check("rows are one width", (function()
        for i, row in ipairs(found.layout.blueprint) do if #row ~= found.w then return false end end
        return true
    end)())
    check("a Molten Heart points at it", Structures.pointTo("GolemLair", 0, 0):find("down") ~= nil)

    -- Counted in rows up from its bottom, a roof can be higher
    local top = found.ty + found.h - 12
    -- Stand in it, call it with the altar
    local player = Players.localPlayer
    local floor = (top + 10) * TILE_SIZE
    local altarX = (found.tx + 19.5) * TILE_SIZE
    player.body:setPosition(altarX - 5 * TILE_SIZE, floor - PLAYER_HEIGHT / 2 - 1)
    manageHitbox()
    local function blockAt(tx, ty) return map:get(tx + map.center.x + 1, map.center.y + 1 - ty) end
    local altar, magma = blockAt(found.tx + 19, top + 9), blockAt(found.tx + 5, top + 10)
    check("the altar and the magma are there", altar and altar.name == "SummoningAltar" and magma and magma.name == "Magma")
    check("the glyph wall teaches Fire", (blockAt(found.tx, top + 8) or {}).rune == "Fire")
    local realUi = uihandler
    uihandler = {toast = function() end}
    altar:interact(player)
    check("the altar wants its Molten Heart", altar:bossHere() == nil)
    require("items.inventories").add(player.inventory, "MoltenHeart", 1)
    altar:interact(player)
    uihandler = realUi
    local golem = altar:bossHere()
    check("the Molten Heart calls the golem", golem ~= nil and golem.name == "MagmaGolem")
    check("it finds the magma of its lair", #golem:findVents() == 12, #golem:findVents())
    check("the door is sealed", (blockAt(found.tx + 39, top + 9) or {}).name == "LairSeal")

    -- Magma burns who stands on it and nobody else
    magma:update(0)
    check("no burn beside the magma", not Statuses.has(player, "burn"))
    player.body:setPosition(magma.x + TILE_SIZE / 2, magma.y - player.height / 2)
    magma:update(0)
    check("standing on magma burns", Statuses.has(player, "burn"))
    player.statuses = nil

    -- Crust and cracks
    golem:update(0)
    local function hit(kind)
        local before = golem.hpBar.currentHP
        golem:damage(100, nil, kind)
        return before - golem.hpBar.currentHP
    end
    local plain = hit()
    check("its crust blocks most of a hit", math.abs(plain - 100 * GOLEM_CRUST) < 1, plain)
    check("Frost hurts it more, Fire less", hit("Frost") > plain and hit("Fire") < plain)
    golem:crack()
    check("cracked it takes all of it", math.abs(hit() - 100) < 1)
    local function openFor(frozen)
        golem:crack()
        golem.statuses = nil
        local time = 0
        while golem:isCracked() and time < 20 do
            if frozen then Statuses.apply(golem, Elements.valuesFor({Frost = 0.5})) end
            golem.casting = nil
            golem:update(1 / 60)
            time = time + 1 / 60
        end
        return time
    end
    local open, frosted = openFor(false), openFor(true)
    check("it closes again", math.abs(open - GOLEM_CRACK_TIME) < 0.1, open)
    check("Frost holds it open, up to a limit", math.abs(frosted - GOLEM_CRACK_TIME - GOLEM_FROST_HOLD) < 0.2, frosted)
    golem.statuses = nil

    -- The throw comes down where it is aimed
    local params = golem.rock:getParams()
    local g = GRAVITY * params.gravityScale
    local landed = true
    for _, across in ipairs({-9, -4, 3, 8}) do
        local dx, dy = Golem.arc(across * TILE_SIZE, 2 * TILE_SIZE, params.speed, g)
        local t = across * TILE_SIZE / (dx * params.speed)
        landed = landed and math.abs(dy * params.speed * t + g * t * t / 2 - 2 * TILE_SIZE) < 2
    end
    check("rocks land where they are aimed", landed)
    check("gravity pulls the rocks", g > 0)

    -- A whole fight: it uses all three attacks, hurts the player and never leaves its arena
    golem.hpBar.currentHP = golem.hpBar.maxHP
    golem:rest()
    -- Health to stand two rocks at once, it leaves when its player dies
    local health = player.hpBar.maxHP
    player.hpBar.maxHP, player.hpBar.currentHP = 2000, 2000
    player.body:setPosition(altarX - 8 * TILE_SIZE, floor - PLAYER_HEIGHT / 2 - 1)
    local seen, hurtBy, out, fell = {}, 0, false, false
    for step = 1, 60 * 120 do
        -- 40 seconds, longer when chance kept one of its attacks back
        if step > 60 * 40 and seen.slam and seen.throw and seen.erupting and seen.breath and seen.quake then
            break
        end
        player.hpBar.currentHP = math.max(player.hpBar.currentHP, 1)
        if player.hpBar.currentHP < player.hpBar.maxHP then
            hurtBy = hurtBy + player.hpBar.maxHP - player.hpBar.currentHP
            player.hpBar.currentHP = player.hpBar.maxHP
        end
        manageHitbox()
        p_world:update(1 / 60)
        golem:update(1 / 60)
        spells:update(1 / 60)
        seen[golem.state] = true
        local gx = golem.body:getWorldCenter()
        out = out or math.abs(gx - altarX) > (GOLEM_ARENA + 1) * TILE_SIZE
        fell = fell or math.abs(golem:floorY() - floor) > TILE_SIZE and step > 60
    end
    player.hpBar.maxHP, player.hpBar.currentHP = health, health
    check("it slams, throws and erupts", seen.slam and seen.throw and seen.erupting)
    check("it breathes fire and brings the roof down", seen.breath and seen.quake)
    check("its attacks hurt", hurtBy > 0, hurtBy)
    check("it stays in its arena, on the floor", not out and not fell)

    -- Its breath burns in front of it and not behind it, where its core is open to hit
    golem.casting, golem.statuses, player.statuses = nil, nil, nil
    golem.body:setPosition(altarX, floor - golem.height / 2)
    golem.state, golem.clock, golem.side = "breath", 0.5, 1
    local function breathed(across, up)
        player.contactImmunity, player.movement.pushX, player.hpBar.currentHP = 0, 0, player.hpBar.maxHP
        player.body:setPosition(altarX + across * TILE_SIZE, floor - player.height / 2 - 1 - (up or 0) * TILE_SIZE)
        golem:breatheOn()
        return player.hpBar.currentHP < player.hpBar.maxHP
    end
    check("its breath hits in front of it", breathed(4) and breathed(7) and Statuses.has(player, "burn"))
    check("not behind it, over it or out of its reach", not breathed(-3) and not breathed(3, 4) and not breathed(10))
    check("its core is open while it breathes", golem:isCracked() and math.abs(hit() - 100) < 1)
    player.statuses = nil
    -- A rock comes down where the player was, and only hits who is still there
    local function rocked(away)
        golem.falling = {}
        player.contactImmunity, player.movement.pushX, player.hpBar.currentHP = 0, 0, player.hpBar.maxHP
        player.body:setPosition(altarX + 9 * TILE_SIZE, floor - player.height / 2 - 1)
        golem:dropRocks()
        player.body:setPosition(altarX + (9 + away) * TILE_SIZE, floor - player.height / 2 - 1)
        golem:updateRocks(GOLEM_ROCK_TIME * 0.9, true)
        local early = player.hpBar.currentHP < player.hpBar.maxHP
        golem:updateRocks(GOLEM_ROCK_TIME * 0.2, true)
        return player.hpBar.currentHP < player.hpBar.maxHP and not early
    end
    check("a rock hits who stays", rocked(0) and #golem.falling == 0)
    check("not who walks on", not rocked(GOLEM_ROCK_TIME * player.movement.maxSpeed / TILE_SIZE))
    golem:dropRocks()
    local seer = Golem:new(altarX, floor - 200)
    seer:applyNetState(golem:netState())
    check("a joined computer sees the rock", #seer.falling == 1 and seer.falling[1].x == golem.falling[1].x)
    seer:destroy()
    golem.falling = {}

    -- A copy on a joined computer shows what it does, a unicorn's too
    for _, name in ipairs({"MagmaGolem", "Unicorn"}) do
        local real, copy = ENTITY_REGISTRY[name]:new(altarX, floor - 200), ENTITY_REGISTRY[name]:new(altarX, floor - 200)
        real.state, real.clock, real.side = name == "Unicorn" and "charge" or "cracked", 1, -1
        copy:applyNetState(real:netState())
        copy:remoteUpdate(0.1)
        check(name .. " copy shows its pose", copy.state == real.state and copy.side == -1 and copy:frame() == real:frame() and copy.clock < 1)
        real.body:destroy()
        copy.body:destroy()
    end

    -- Beaten: a core for every player in the fight, the lair opens
    local friend = require("entities.player"):new(altarX + 100, floor - 100, "Bo")
    Players.add(friend, false)
    local Inventories = require "items.inventories"
    golem:damage(1e6, nil, nil, player)
    check("everyone in the fight gets a core", Inventories.count(player.inventory, "MagmaticCore") == 1
        and Inventories.count(friend.inventory, "MagmaticCore") == 1)
    check("the lair is cleared", Structures.isCleared(found.id))
    initVars()
end


function Tests.bossLoot()
    section = "bossLoot"
    local Players = require "entities.players"
    local Inventories = require "items.inventories"
    local ToolLook = require "animations.toolLook"
    local names = {"Unicorn", "KnightLord", "MagmaGolem", "StormElemental", "IcePhoenix", "MarshToad"}
    initVars()
    local player = Players.localPlayer
    local arcanite = BLOCK_REGISTRY.ArcaniteOre:new(0, 0, TILE_SIZE, TILE_SIZE).damageThreshold
    for _, name in ipairs(names) do
        local class = ENTITY_REGISTRY[name]
        -- A whole set, every part with its own picture, none of it carried by enemies
        local slots = {}
        for i, item in ipairs(class.lootChoice) do
            local part = ITEM_REGISTRY[item].part
            slots[part.kind] = item
            check(item .. " has its own sprite", ToolLook.sprite(item) ~= nil)
            check(item .. " says what it does", #Tools.describe({item = item, count = 1}) > 1 and Tools.describe({item = item, count = 1})[2].text ~= "No special effect")
            if name ~= "Unicorn" then check("enemies dont carry " .. item, part.enemyLevels == nil) end
        end
        check(name .. " has a core, both rods and a mote", slots.core and slots.rod and slots.largeRod and slots.mote and #class.lootChoice == 4)
        check(name .. " set builds a wand and a staff", Tools.build("Wand", {slots.rod, slots.core, slots.mote}) ~= nil
            and Tools.build("Staff", {slots.largeRod, slots.core, slots.core, slots.mote}) ~= nil)
        check(name .. " core digs what it should", (ITEM_REGISTRY[slots.core].part.digCap > arcanite) == (name ~= "Unicorn" and name ~= "KnightLord"))

        -- The first win gives the core, after that core, rod and mote are as likely
        local boss = setmetatable({}, {__index = class})
        player.bossCores = {}
        check(name .. " gives its core first", boss:rollLoot(player) == slots.core and player.bossCores[name] == true)
        local counts, N = {core = 0, rod = 0, largeRod = 0, mote = 0}, 6000
        for i = 1, N do
            local kind = ITEM_REGISTRY[boss:rollLoot(player)].part.kind
            counts[kind] = counts[kind] + 1
        end
        local rods = counts.rod + counts.largeRod
        check(name .. " shares its roll evenly", math.abs(counts.core / N - 1 / 3) < 0.04 and math.abs(counts.mote / N - 1 / 3) < 0.04
            and math.abs(rods / N - 1 / 3) < 0.04 and math.abs(counts.rod / rods - 0.5) < 0.06,
            counts.core .. " / " .. rods .. " / " .. counts.mote)
    end

    -- Every player in the fight gets exactly one part, one that is far away gets none
    local x, y = player.body:getWorldCenter()
    local friend = require("entities.player"):new(x + 100, y, "Bo")
    local away = require("entities.player"):new(x + 400 * TILE_SIZE, y, "Cy")
    Players.add(friend, false)
    Players.add(away, false)
    local function parts(who, class)
        local n = 0
        for i, item in ipairs(class.lootChoice) do n = n + Inventories.count(who.inventory, item) end
        return n
    end
    for _, name in ipairs(names) do
        local class = ENTITY_REGISTRY[name]
        for round = 1, 3 do
            local boss = class:new(x, y - 100)
            if boss.fighters ~= nil and round == 3 then boss.fighters.Cy = true end      -- The storm: hurting it counts from anywhere
            boss:dropLoot()
            boss.body:destroy()
            local far = name == "StormElemental" and round == 3 and 1 or 0
            check(name .. " win " .. round .. " gives one part each", parts(player, class) == round and parts(friend, class) == round
                and parts(away, class) == far, parts(player, class) .. " " .. parts(friend, class) .. " " .. parts(away, class))
        end
        check(name .. " core was among them", Inventories.count(friend.inventory, class.lootChoice[1]) >= 1)
    end
    Players.remove(friend)
    Players.remove(away)

    -- Who got a core is saved, broken data isnt believed
    player.bossCores = {MagmaGolem = true}
    local saved = savePlayer(player)
    player.bossCores = {}
    player:load(saved)
    check("the first win is saved", player.bossCores.MagmaGolem == true and player.bossCores.Unicorn == nil)

    -- What the parts do to a cast
    local Spell = require "magic.spell"
    local function cast(tool, form, params)
        local effect = Tools.effect({mainHand = tool})
        params = setmetatable(params, {__index = BASE_SPELL_PARAMS})
        Spell.applyMods(params, form, {combatStats = {spellMods = effect.spells}})
        return params, effect
    end
    local storm = Tools.build("Wand", {"FulguriteRod", "StormCore", "StormMote"})
    local p, e = cast(storm, "Bullet", {chainTargets = 2, chainRange = 100, speed = 100})
    check("Storm parts: one more jump, further, faster", p.chainTargets == 3 and math.abs(p.chainRange - 125) < 0.01 and math.abs(p.speed - 120) < 0.01, p.chainTargets)
    p = cast(storm, "Bullet", {chainTargets = 0, chainRange = 0, speed = 100})
    check("Storm Core adds no lightning to other spells", p.chainTargets == 0)
    p = cast(Tools.build("Wand", {"PhoenixFeatherRod", "FrozenCore", "RimeMote"}), "Bullet", {frostSlow = 0.4, frostTime = 3, speed = 100})
    check("Frozen Core: stronger, longer frost", math.abs(p.frostSlow - 0.46) < 0.001 and math.abs(p.frostTime - 3.75) < 0.001)
    local venom = Tools.build("Wand", {"ToadboneRod", "VenomCore", "VenomMote"})
    p = cast(venom, "Bullet", {poisonDps = 2, poisonMax = 3, poisonTime = 8})
    check("Venom parts: more stacks, longer poison", p.poisonMax == 5 and math.abs(p.poisonTime - 10.4) < 0.001, p.poisonMax)
    p = cast(venom, "Bullet", {poisonDps = 0, poisonMax = 0, poisonTime = 0})
    check("Venom Core adds no poison to other spells", p.poisonMax == 0)
    p = cast(Tools.build("Wand", {"UnicornHornRod", "RadiantCore", "RadiantMote"}), "Laser", {damage = 10})
    check("Radiant Core: stronger beams", math.abs(p.damage - 10 * 1.1 * 1.15) < 0.001, p.damage)
    initVars()
end


function Tests.toad()
    section = "toad"
    -- The Marsh Toad, its hollow and its trap(see entities/marshToad, structures/toadHollow)
    local Structures = require "world_utils.structures"
    local Biomes = require "world_utils.biomes"
    local Statuses = require "magic.statuses"
    local Inventories = require "items.inventories"
    local Crafting = require "items.crafting"
    local Players = require "entities.players"
    local Toad = ENTITY_REGISTRY.MarshToad
    local realUi = uihandler
    uihandler = {toast = function() end}
    initVars()

    check("mage towers dont teach Poison with one", Structures.bossRunes().Poison == true)
    local left = 0
    for name in pairs(RUNE_REGISTRY) do
        local starts = Structures.bossRunes()[name] == true
        for i, start in ipairs(STARTING_RUNES) do starts = starts or start == name end
        if not starts then left = left + 1 end
    end
    check("towers still have runes to teach", left >= 5, left)
    print("  runes left for mage towers: " .. left)

    -- Where it is, over a few seeds
    local seedKept, near, inMarsh, worst = map.seed, 0, true, 0
    for seed = 1, 6 do
        map.seed = seed * 7919
        local found = Structures.nearest("ToadHollow", 0)
        if found ~= nil then
            near, worst = near + 1, math.max(worst, math.abs(found.tx))
            inMarsh = inMarsh and Biomes.surface(found.tx + math.floor(found.w / 2), map.seed, map.settings).name == "Marsh"
        end
    end
    print("  hollow: " .. near .. " of 6 seeds, the furthest " .. worst .. " tiles away")
    check("most worlds have one", near >= 5, near)
    check("always in the marsh", inMarsh)
    map.seed = seedKept
    local found = Structures.nearest("ToadHollow", 0)
    if found == nil then
        map.seed = 7919
        found = Structures.nearest("ToadHollow", 0)
    end
    check("rows are one width", (function()
        for i, row in ipairs(found.layout.blueprint) do if #row ~= found.w then return false end end
        return true
    end)())
    check("a Bug Trap points at it", Structures.pointTo("ToadHollow", 0, 0) ~= nil)
    local recipe = nil
    for i, input in ipairs(ITEM_REGISTRY.BugTrap.recipes[1].inputs) do recipe = recipe or input.item == "ArcaniteBar" end
    check("the trap takes arcanite, so it comes after the golem", recipe)

    -- Counted in rows up from its bottom, a roof can be higher
    local top = found.ty + found.h - 18
    -- Call it
    local player = Players.localPlayer
    local floor, altarX = (top + 16) * TILE_SIZE, (found.tx + 19.5) * TILE_SIZE
    local function stand(who, tiles)
        who.body:setPosition(altarX + tiles * TILE_SIZE, floor - who.height / 2 - 1)
        who.body:setLinearVelocity(0, 0)
        who.movement.pushX = 0
    end
    stand(player, -6)
    manageHitbox()
    local function blockAt(tx, ty) return map:get(tx + map.center.x + 1, map.center.y + 1 - ty) end
    local function named(c, r) return (blockAt(found.tx + c, top + r) or {}).name end
    check("its blocks are there", named(19, 15) == "SummoningAltar" and named(5, 16) == "Bog" and named(8, 16) == "LairLilyPad" and named(20, 16) == "LairMud")
    check("the glyph wall teaches Poison", (blockAt(found.tx, top + 14) or {}).rune == "Poison")
    -- Every ledge of the shaft can be jumped to: at most three rows apart, open over it
    local rows = {}
    local first = 4 - (top - found.ty)
    for r = first, 15 do if named(40, r) == "LairMud" or named(45, r) == "LairMud" then table.insert(rows, r) end end
    local climb = #rows > 0 and 16 - rows[#rows] <= 3 and rows[1] <= first + 1
    for i = 2, #rows do climb = climb and rows[i] - rows[i - 1] <= 3 end
    check("the shaft can be climbed", climb, table.concat(rows, " "))
    local altar = blockAt(found.tx + 19, top + 15)
    altar:interact(player)
    check("the altar wants its Bug Trap", altar:bossHere() == nil)
    Inventories.add(player.inventory, "BugTrap", 1)
    altar:interact(player)
    local toad = altar:bossHere()
    check("the Bug Trap calls the toad", toad ~= nil and toad.name == "MarshToad")
    check("the way in is sealed", named(39, 15) == "LairSeal")

    local function step(n, each)
        for i = 1, n do
            manageHitbox()
            p_world:update(1 / 60)
            toad:update(1 / 60)
            spells:update(1 / 60)
            if each ~= nil and each() then return i end
        end
    end
    local function place(tiles)
        toad.body:setPosition(altarX + tiles * TILE_SIZE, floor - toad.height / 2 - 1)
        toad.body:setLinearVelocity(0, 0)
        toad.casting = nil
        toad:rest()
        toad.clock = 99
        step(5)
    end
    -- Far more health than a player has, dying would end the fight
    local function heal() player.hpBar.maxHP, player.hpBar.currentHP, player.statuses, player.contactImmunity = 1e5, 1e5, nil, 0 end

    -- The leap: lands on its shadow, shakes who stands near and not who is in the air
    place(-2)
    stand(player, 6)
    heal()
    toad.leaps = 1
    toad:crouch(player, "plain")
    local mark = toad.path[3]
    local highest = math.huge
    local landed = step(200, function()
        highest = math.min(highest, toad:floorY())
        stand(player, 6 + 3.5)      -- Beside it, off its body
        return toad.state == "land"
    end)
    local lx = toad.body:getWorldCenter()
    check("it lands on its shadow", landed ~= nil and math.abs(lx - mark) < 6 and math.abs(toad:floorY() - floor) < 6, lx - mark)
    check("it leaps high", floor - highest > 4 * TILE_SIZE, (floor - highest) / TILE_SIZE)
    check("the shock hurts who stands near", player.hpBar.currentHP < player.hpBar.maxHP)
    -- Right under it: hit, and it still comes down to the floor
    place(-2)
    heal()
    stand(player, 6)
    toad.leaps = 1
    toad:crouch(player)
    step(200, function() stand(player, 6) return toad.state == "land" end)
    check("it lands through a player, on the floor", math.abs(toad:floorY() - floor) < 6 and player.hpBar.currentHP <= player.hpBar.maxHP - TOAD_LEAP_DAMAGE + 1,
        toad:floorY() - floor)
    lx = toad.body:getWorldCenter()
    heal()
    player.body:setPosition(lx + 3.5 * TILE_SIZE, floor - player.height / 2 - 1.5 * TILE_SIZE)
    toad:land()
    check("jumping over the shock works", player.hpBar.currentHP == player.hpBar.maxHP)

    -- The tongue: catches, pulls to its mouth and bites
    place(-2)
    stand(player, 7)
    heal()
    toad.state, toad.clock = "aim", 0.8
    toad:aimAt(player)
    local caught = step(120, function() return toad.state == "reel" end)
    check("the tongue catches", caught ~= nil)
    step(40, function()         -- What the player's own update does with a push
        local _, vy = player.body:getLinearVelocity()
        player.movement.pushX = player.movement.pushX * math.exp(-PUSH_DECAY / 60)
        player.body:setLinearVelocity(player.movement.pushX, vy)
        return toad.state == "bite"
    end)
    local mx, my = toad:mouth()
    local px, py = player.body:getWorldCenter()
    check("it pulls to its mouth", distance(mx, my, px, py) < 2.2 * TILE_SIZE, distance(mx, my, px, py) / TILE_SIZE)
    local before = player.hpBar.currentHP
    step(40, function() return toad.state == "rest" end)
    check("and bites", player.hpBar.currentHP < before)
    check("its touch hurts again after", toad.contactDamage == TOAD_TOUCH)
    local gone = require("entities.player"):new(altarX, floor - 100, "Bo")
    toad.state, toad.clock, toad.caught, toad.tipX, toad.tipY = "reel", 0.4, gone, 0, 0
    gone.body:destroy()
    check("who leaves the game on its tongue doesnt break it", pcall(toad.update, toad, 1 / 60))

    -- A block in the way: stuck, and hurt more
    place(-2)
    stand(player, 7)
    heal()
    local wallX, wallY = found.tx + 22, top + 14
    local built = {}
    for r = 0, 1 do
        local x, y = wallX + map.center.x + 1, map.center.y + 1 - (wallY + r)
        map:set(x, y, map:newBlock("Stone", x, y))
        table.insert(built, {x, y})
    end
    toad.state, toad.clock = "aim", 0.5
    toad:aimAt(player)
    local stuck = step(120, function() return toad.state == "stuck" end)
    check("a block stops the tongue and it sticks", stuck ~= nil and player.hpBar.currentHP == player.hpBar.maxHP)
    local hp = toad.hpBar.currentHP
    toad:damage(50)
    local open = hp - toad.hpBar.currentHP
    toad:rest()
    hp = toad.hpBar.currentHP
    toad:damage(50)
    check("stuck it is hurt more", math.abs(open / (hp - toad.hpBar.currentHP) - TOAD_STUCK_HURT) < 0.01, open)
    for i, at in ipairs(built) do map:set(at[1], at[2], nil) end

    -- Bubbles drift after a player slower than one walks, pop on them and on any spell
    place(-8)
    stand(player, 3)
    heal()
    toad.bubbles = {}
    toad:blow()
    check("it blows three bubbles", #toad.bubbles == 3, #toad.bubbles)
    -- Right at its mouth: no hit at once, and a cluster only hurts once
    local cluster = {}
    for i = 1, 5 do cluster[i] = {x = player.body:getX() + i * 4, y = player.body:getY(), vx = 0, vy = 0, time = TOAD_BUBBLE_TIME} end
    local blown = toad.bubbles
    toad.bubbles = cluster
    toad:updateBubbles(0.1)
    check("a new bubble doesnt hurt yet", #toad.bubbles == 5 and player.hpBar.currentHP > 1e5 - 1)
    local full = player.hpBar.currentHP
    toad:updateBubbles(0.5)
    toad:updateBubbles(0.01)
    check("five on one player hurt once", full - player.hpBar.currentHP <= TOAD_BUBBLE_DAMAGE + 1 and full > player.hpBar.currentHP, full - player.hpBar.currentHP)
    toad.bubbles = blown
    heal()
    local reached = step(60 * 8, function() stand(player, 3) return player.hpBar.currentHP < 1e5 - 1 end)
    check("they find who stands still", reached ~= nil and reached > 60, reached)
    check("and poison them", Statuses.has(player, "poison"))
    toad.bubbles = {{x = altarX - 6 * TILE_SIZE, y = floor - 40, vx = 0, vy = 0, time = 8}}
    stand(player, -3)
    heal()
    local walked = step(60 * 4, function()
        player.body:setPosition(math.min(altarX + 13 * TILE_SIZE, player.body:getX() + BASE_MOVE_SPEED * 0.9 / 60), floor - player.height / 2 - 1)
        return player.hpBar.currentHP < 1e5 - 1
    end)
    check("not who walks away", walked == nil, walked)
    local Spell = require "magic.spell"
    for i, form in ipairs({"Bullet", "Laser", "Area"}) do
        stand(player, -10)
        toad.body:setPosition(altarX + 10 * TILE_SIZE, floor - toad.height / 2 - 1)
        local px, py = player.body:getWorldCenter()
        toad.bubbles = {{x = px + 3 * TILE_SIZE, y = py, vx = 0, vy = 0, time = 8}}
        local spell = Spell:new(form, {"Damage", false, false, false, false, false})
        player.manaBar.currentMana = player.manaBar.maxMana
        spell:shoot(player, px + 20, py, 1, 0)
        check("a " .. form .. " pops one", step(30, function() return #toad.bubbles == 0 end) ~= nil)
        step(40)
    end
    toad.bubbles = {}

    -- The gulp and the burrow get who stands still, and walking away in time is enough, both halves of the fight
    local function against(start, at, begin, walk)
        -- True when it hurt a player that starts so many tiles from the altar. walk(x, toad's x) is the way they go,
        -- after a moment to see it
        place(at)
        stand(player, start)
        heal()
        begin()
        local waited, state, sunkHits = 0, toad.state, 0
        local hurt = false
        step(60 * 8, function()
            waited = waited + 1 / 60
            if toad.state ~= state then state, waited = toad.state, state == "swell" and waited or 0 end
            local push = player.movement.pushX * math.exp(-PUSH_DECAY / 60)
            player.movement.pushX = push
            local _, vy = player.body:getLinearVelocity()
            local way = waited > 0.35 and walk and walk(player.body:getX(), (toad.mound or {x = toad.body:getX()}).x) or 0
            player.body:setLinearVelocity(push + way * BASE_MOVE_SPEED * 0.9, vy)
            if toad.state == "under" then
                local hp = toad.hpBar.currentHP
                toad:damage(500)
                sunkHits = sunkHits + hp - toad.hpBar.currentHP
            end
            hurt = hurt or player.hpBar.currentHP < 1e5 - 1
            return toad.state == "rest"
        end)
        check("nothing reaches it under the floor", sunkHits == 0, sunkHits)
        return hurt
    end
    local function away(x, from) return x < from and -1 or 1 end
    local function gulp() toad.state, toad.clock, toad.side = "swell", 0.75, 1 end
    local function burrow() toad.burrows = 1 toad:sink() end
    for i, health in ipairs({1, 0.4}) do
        local when = health < 0.5 and " under half health" or ""
        toad.hpBar.currentHP = toad.hpBar.maxHP * health
        check("the gulp gets who stands still" .. when, against(1, -4, gulp))
        check("not who walks away" .. when, not against(1, -4, gulp, function() return player.body:getX() < altarX + 15 * TILE_SIZE and 1 or 0.6 end))
        toad.hpBar.currentHP = toad.hpBar.maxHP * health
        check("nor who is behind it" .. when, not against(-9, -4, gulp))
        for try = 1, 3 do
            local start = -11 + try * 5
            check("the burst gets who stands still" .. when, against(start, start + 6, burrow))
            check("not who walks off" .. when, not against(start, start + 6, burrow, function(x, from)
                return toad.state == "under" and toad.clock <= 0.85 - 0.35 and away(x, from) or 0
            end))
        end
    end
    check("it is solid again after", toad.through == nil and select("#", toad.fixture:getMask()) == 0)
    toad.burrows = 2
    toad:sink()
    local bursts, was = 0, nil
    step(60 * 8, function()
        if toad.state == "burst" and was ~= "burst" then bursts = bursts + 1 end
        was = toad.state
        return was == "rest"
    end)
    check("under half health it comes out twice", bursts == 2, bursts)

    -- Leaps come in three kinds, the tongue shoots twice and attacks follow each other when it is low
    local times = {}
    for i, kind in ipairs({"quick", "plain", "high"}) do
        place(-6)
        stand(player, 4)
        toad.leaps = 1
        toad:crouch(player, kind)
        times[i] = step(200, function() heal() stand(player, 4) return toad.state == "land" end) or 0
        check("a " .. kind .. " leap lands on the floor", math.abs(toad:floorY() - floor) < 6, toad:floorY() - floor)
    end
    check("and takes its own time", times[1] + 15 < times[2] and times[2] + 10 < times[3], table.concat(times, " "))
    place(-4)
    stand(player, 3)
    toad.lashes, toad.state, toad.clock = 1, "aim", 0.3
    toad:aimAt(player)
    local shots, last = 0, nil
    step(60 * 5, function()
        player.body:setPosition(altarX + 15 * TILE_SIZE, floor - 200)
        if toad.state == "tongue" and last ~= "tongue" then shots = shots + 1 end
        last = toad.state
        return last == "stuck"
    end)
    check("a second tongue before it gets stuck", shots == 2 and last == "stuck", shots)
    toad.chain, toad.hpBar.currentHP = 0, toad.hpBar.maxHP * 0.2
    toad:rest()
    local long, chained = toad.clock, toad.chain
    toad:rest()
    check("low it goes on without a rest", chained == 2 and toad.clock < 0.2 and long > toad.clock, chained)
    toad.chain = 0

    -- A whole fight: every attack, it hurts, stays in its arena and out of the walls
    heal()
    toad.hpBar.currentHP = toad.hpBar.maxHP
    place(0)
    toad.clock = 0.1
    local seen, hurtBy, out = {}, 0, false
    local t = 0
    step(60 * 240, function()         -- A minute, longer when chance kept an attack back
        t = t + 1 / 60
        hurtBy = hurtBy + player.hpBar.maxHP - player.hpBar.currentHP
        heal()
        stand(player, math.sin(t * 0.5) * 14)
        seen[toad.state] = true
        local tx, ty = toad.body:getWorldCenter()
        out = out or math.abs(tx - altarX) > TOAD_ARENA * TILE_SIZE or (toad.state ~= "under" and toad:floorY() > floor + TILE_SIZE + 4) or ty < (top + 6) * TILE_SIZE
        return t > 60 and seen.leap and seen.blow and seen.tongue and seen.gulp and seen.burst
    end)
    check("it leaps, blows bubbles and uses its tongue", seen.leap and seen.blow and seen.tongue)
    check("it gulps and burrows", seen.gulp and seen.burst)
    check("its attacks hurt", hurtBy > 0, hurtBy)
    check("it stays in its hall", not out)

    -- A copy on a joined computer, and data that isnt one
    local real, copy = Toad:new(altarX, floor - 200), Toad:new(altarX, floor - 200)
    real.state, real.clock, real.side, real.tipX, real.tipY = "stuck", 1, -1, 50, 60
    real.bubbles, real.aimX, real.aimY, real.path = {{x = 10, y = 20, vx = 100, vy = 0, time = 3}}, 1, 0, {1, 2, 3, 4}
    copy:applyNetState(real:netState())
    copy:remoteUpdate(0.1)
    check("a copy shows its tongue and bubbles", copy.tipX == 50 and math.abs(copy.bubbles[1].x - 20) < 1 and copy.path[4] == 4 and copy:frame() == real:frame())
    real.state, real.mound = "under", {x = 30, y = 40}
    copy:applyNetState(real:netState())
    copy:remoteUpdate(0.1)
    check("a copy goes under and shows where", copy.mound.x == 30 and copy.through == "all")
    for i, state in ipairs({"swell", "gulp", "sink", "under", "burst"}) do
        copy.state = state
        check("a copy draws its " .. state, pcall(copy.drawTells, copy) and pcall(copy.draw, copy))
    end
    copy:applyNetState({path = {1, "x"}, tip = 5, aim = {}, mound = {"a"}, bubbles = {{1}, "a"}})
    check("broken data is left out", copy.path == nil and copy.mound == nil and copy.tipX == nil and copy.aimX == nil and #copy.bubbles == 0)
    real.body:destroy()
    copy.body:destroy()

    toad:rest()      -- Nothing reaches it under the floor
    toad:damage(1e6, nil, nil, player)
    check("the hollow is cleared", Structures.isCleared(found.id))
    check("its core on a first win", Inventories.count(player.inventory, "VenomCore") == 1)
    uihandler = realUi
    initVars()
end


function Tests.castle()
    section = "castle"
    -- The knights' castle, its pairs of knights and the Knight Lord(see structures/knightCastle, entities/castleKnights)
    local Structures = require "world_utils.structures"
    local Biomes = require "world_utils.biomes"
    local Players = require "entities.players"
    local Bullet = require "forms.bullet"
    local Form = require "forms.form"
    initVars()
    local player = Players.localPlayer
    local realUi = uihandler
    uihandler = {toast = function() end}
    local def
    for i, each in ipairs(STRUCTURE_REGISTRY) do if each.name == "KnightCastle" then def = each end end
    check("rows are one width", (function()
        for i, row in ipairs(def.blueprint) do if #row ~= #def.blueprint[1] then return false end end
        return true
    end)())
    check("its ground row is its last", def.ground == #def.blueprint)
    check("seven guards", def.guardCount == 7, def.guardCount)
    local seedKept = map.seed
    check("mage towers dont teach Block with one", Structures.bossRunes().Block == true)
    local near, plains, worst = 0, true, 0
    for seed = 1, 6 do
        map.seed = seed * 7919
        local found = Structures.nearest("KnightCastle", 0)
        if found ~= nil then
            near, worst = near + 1, math.max(worst, math.abs(found.tx))
            plains = plains and Biomes.surface(found.tx + 32, map.seed, map.settings).name == "Plains"
        end
    end
    print("  castle: " .. near .. " of 6 seeds, the furthest " .. worst .. " tiles away")
    check("most worlds have one, in the plains", near >= 5 and plains, near)
    map.seed = seedKept
    local found = Structures.nearest("KnightCastle", 0)
    if found == nil then
        map.seed = 7919
        found = Structures.nearest("KnightCastle", 0)
    end
    check("its knights are strong anywhere", Structures.level(found) >= CASTLE_LEVEL)
    local real = true
    for i, band in ipairs(def.loot) do
        for j, entry in ipairs(band.always) do real = real and ITEM_REGISTRY[entry[1]] ~= nil end
        for j, pool in ipairs(band.pools) do
            for k, entry in ipairs(pool) do real = real and ITEM_REGISTRY[entry[1]] ~= nil end
        end
    end
    check("its loot is real items", real)

    local function blockAt(c, r) return map:get(found.tx + c + map.center.x + 1, map.center.y + 1 - (found.ty + r)) end
    local function stand(c, r)
        player.body:setPosition((found.tx + c + 0.5) * TILE_SIZE, (found.ty + r + 1) * TILE_SIZE - player.height / 2 - 1)
        player.body:setLinearVelocity(0, 0)
        manageHitbox()
    end
    for i, c in ipairs({4, 20, 36, 52, 60}) do
        stand(c, 5)
        stand(c, 20)
    end
    local throne, gate = blockAt(56, 20), blockAt(34, 19)
    check("throne, gate, glyph and chests are there", throne and throne.name == "Throne" and throne.boss == "KnightLord"
        and gate and gate.name == "LairGate" and (blockAt(61, 18) or {}).rune == "Block" and (blockAt(3, 6) or {}).name == "IronChest")
    local loaded = map:blockOfEntry(require("world_utils.map").blockEntry(throne), throne.mx, throne.my)
    check("a saved throne keeps its lord", loaded.lairId == found.id and loaded.boss == "KnightLord")
    Structures.spawnGuards()
    local shields, lances, guards = {}, {}, {}
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.structureId == found.id then
            table.insert(guards, enemy)
            if enemy.name == "ShieldKnight" then table.insert(shields, enemy) end
            if enemy.name == "LanceKnight" then table.insert(lances, enemy) end
        end
    end
    check("three pairs and an archer", #guards == 7 and #shields == 3 and #lances == 3)
    check("every lancer has its shield", (function()
        for i, lancer in ipairs(lances) do if lancer:partner() == nil then return false end end
        return true
    end)())
    check("in full iron with a shield", shields[1].equipment.head and shields[1].equipment.offHand.item == "IronShield")

    -- The shield: from the front it stops most of a hit, not from behind, above, an area, a burn or while it is down
    local knight = shields[1]
    knight:face("left")
    knight.hpBar.maxHP, knight.hpBar.currentHP = 1e6, 1e6
    local function spellHit(wayX, wayY, around)
        local before = knight.hpBar.currentHP
        Form.hit({damageFor = function() return 100 end, digReach = function() return 1 end, player = player, critChance = 0,
            aroundShields = around}, knight, nil, nil, wayX, wayY)
        return before - knight.hpBar.currentHP
    end
    local realSpells = spells
    spells = setmetatable({trigger = function() end}, {__index = realSpells})
    local open = spellHit(-1, 0)
    check("its shield stops the front", math.abs(spellHit(1, 0) / open - KNIGHT_SHIELD) < 0.01, spellHit(1, 0) / open)
    check("not from above or an area", spellHit(0.2, 1) == open and spellHit(1, 0, true) == open)
    knight.state = "open"
    check("not while it is down", spellHit(1, 0) == open)
    knight.state = "guard"
    local before = knight.hpBar.currentHP
    knight:damage(100, nil, "Fire")
    check("burns go around it", before - knight.hpBar.currentHP > 50)
    spells = realSpells
    check("areas and traps say they go around", require("forms.area").aroundShields and require("forms.trap").aroundShields and not Bullet.aroundShields)

    -- A fight in the corridor with the first pair
    local pair = {}
    for i, enemy in ipairs(guards) do
        local x, y = enemy.body:getWorldCenter()
        if math.abs(y - (found.ty + 20) * TILE_SIZE) < 2 * TILE_SIZE and x < (found.tx + 20) * TILE_SIZE then table.insert(pair, enemy) end
    end
    check("a pair holds the way in", #pair == 2)
    stand(6, 20)
    local seen, hurt, longest, behind, steps = {}, 0, 0, 0, 0
    for step = 1, 60 * 20 do
        hurt = hurt + player.hpBar.maxHP - player.hpBar.currentHP
        player.hpBar.currentHP = player.hpBar.maxHP
        if step % 300 == 0 then      -- Everyone back to where they started
            stand(5, 20)
            for i, enemy in ipairs(pair) do
                enemy.body:setPosition((found.tx + (enemy.name == "ShieldKnight" and 13 or 15)) * TILE_SIZE, enemy.body:getY())
            end
        end
        manageHitbox()
        p_world:update(1 / 60)
        player:checkContactDamage(1 / 60)
        for i, enemy in ipairs(pair) do
            enemy:update(1 / 60)
            seen[enemy.state] = true
            if enemy.reach ~= nil then longest = math.max(longest, enemy:reach()) end
        end
        if step > 120 then
            local a, b = pair[1], pair[2]
            if a.name == "LanceKnight" then a, b = b, a end
            local px, ax, bx = player.body:getX(), a.body:getX(), b.body:getX()
            steps = steps + 1
            behind = behind + (math.abs(bx - px) > math.abs(ax - px) and 1 or 0)
        end
    end
    check("bash and lance both come", seen.raise and seen.bash and seen.open and seen.aim and seen.thrust and seen.pull)
    check("the lance stretches", math.abs(longest - LANCE_REACH) < 2, longest)
    check("the lancer stays behind", behind / steps > 0.8, behind / steps)
    check("they hurt", hurt > 0, hurt)

    -- A joined computer's copy
    local copy = ENTITY_REGISTRY.LanceKnight:new(0, 0)
    pair[1].aim, pair[2].aim = 0.2, 0.2
    local original = pair[1].name == "LanceKnight" and pair[1] or pair[2]
    original.state, original.clock = "thrust", 0.25
    copy:applyNetState(original:netState())
    check("a copy shows the thrust", copy.state == "thrust" and copy.aim == 0.2 and copy.equipment.head ~= nil)
    copy:remoteUpdate(1 / 60)
    copy:applyNetState({knight = {1, {}}})
    copy:destroy()

    -- He sits until the guards are dead and someone comes in
    stand(50, 20)
    throne:update(0)
    check("he sits while guards live", throne:taken() and Structures.bossOf(found.id) == nil)
    for i, guard in ipairs(guards) do
        guard.hpBar.currentHP = 1
        guard:damage(1e6, nil, nil, player)
    end
    check("the guards dont clear it", Structures.guardsLeft(found.id) == 0 and not Structures.isCleared(found.id))
    for r = 18, 20 do blockAt(34, r):update(0) end
    check("the gate opens", blockAt(34, 19) == nil)
    stand(36, 20)
    throne:update(0)
    check("not from the door", throne:taken())
    stand(47, 20)
    throne:update(0)
    local lord = Structures.bossOf(found.id)
    check("he stands up", lord ~= nil and lord.name == "KnightLord" and not throne:taken() and (blockAt(34, 19) or {}).name == "LairSeal")
    check("his arena is the hall", math.abs(lord.arena - 13) < 0.6, lord.arena)
    lord.hpBar.maxHP, lord.hpBar.currentHP = 1e6, 1e6
    local out, wall = 0, 0
    seen, hurt = {}, 0
    local function fight(seconds, beside)
        -- beside stands next to him instead of moving around the hall: he only cleaves at a player that close
        for step = 1, 60 * seconds do
            if beside and step % 30 == 1 then
                local column = math.floor(lord.body:getX() / TILE_SIZE) - found.tx + 1
                stand(column + (column > 46 and -2 or 2), 20)
            end
            hurt = hurt + player.hpBar.maxHP - player.hpBar.currentHP
            player.hpBar.currentHP = player.hpBar.maxHP
            if not beside and step % 240 == 0 then stand(step % 480 == 0 and 40 or 50, 20) end
            manageHitbox()
            p_world:update(1 / 60)
            player:checkContactDamage(1 / 60)
            lord:update(1 / 60)
            spells:update(1 / 60)
            seen[lord.state] = true
            out = math.max(out, math.abs(lord.body:getX() - lord.altarX) / TILE_SIZE)
            for r = 17, 20 do
                for c = 35, 60 do
                    if (blockAt(c, r) or {}).name == "ManaBlock" then wall = math.max(wall, 21 - r) end
                end
            end
        end
    end
    fight(40)
    for try = 1, 5 do
        if seen.swing and seen.rush and seen.bolt and wall == LORD_WALL_HEIGHT then break end
        fight(20, not seen.swing)
    end
    check("he cleaves, walls and rushes, and shoots", seen.swing and seen.rush and seen.bolt,
        "cleave " .. tostring(seen.swing) .. ", rush " .. tostring(seen.rush) .. ", bolt " .. tostring(seen.bolt))
    check("his wall stands up from the floor", wall == LORD_WALL_HEIGHT, wall)
    check("his attacks hurt", hurt > 0, hurt)
    check("he stays in his hall", out < 13, out)
    -- The rush crosses the hall: no floor seam holds him, he runs through his player and stops at the wall behind
    lord.casting, lord.called = nil, true
    lord.body:setPosition(lord.altarX + 8 * TILE_SIZE, lord.body:getY())
    lord.body:setLinearVelocity(0, 0)
    player.body:setPosition(lord.altarX + TILE_SIZE, lord.body:getY())
    player.body:setLinearVelocity(0, 0)
    player.contactImmunity, player.hpBar.currentHP = 0, player.hpBar.maxHP
    for step = 1, 400 do spells:update(1 / 60) end      -- The last wall is gone
    for step = 1, 60 do         -- The fight can end in the middle of a leap, his wall comes up from where he stands
        manageHitbox()
        p_world:update(1 / 60)
    end
    lord.body:setPosition(lord.altarX + 8 * TILE_SIZE, lord.body:getY())
    player.body:setPosition(lord.altarX + TILE_SIZE, lord.body:getY())
    lord:turnTo(player)
    lord:raiseWall(player)
    local wallBlock = map:solidAt(lord.altarX + (1 - LORD_WALL_GAP) * TILE_SIZE, lord:floorY() - TILE_SIZE / 2)
    check("his wall takes more than a hit", wallBlock and wallBlock.name == "ManaBlock" and wallBlock.hpBar.maxHP == LORD_WALL_HP)
    lord.state, lord.clock = "ready", 0
    local from, steps, least = lord.body:getX(), 0, player.hpBar.maxHP
    repeat
        steps = steps + 1
        manageHitbox()
        p_world:update(1 / 60)
        lord:update(1 / 60)
        least = math.min(least, player.hpBar.currentHP)
    until lord.state == "daze" or steps > 200
    local ran = (from - lord.body:getX()) / TILE_SIZE
    check("his rush reaches the wall behind his player", ran > 8.5 and steps < 80, ran .. " tiles in " .. steps .. " steps")
    check("it hits who he runs through", least < player.hpBar.maxHP)
    -- His blade cuts ahead of him: over its middle, not past its tip or over it
    lord.side, lord.state, lord.clock = -1, "rush", 1
    lord.body:setPosition(lord.altarX + 8 * TILE_SIZE, lord.body:getY())     -- Away from his wall, it would stop the blade
    lord:updateAnimation(0, false)
    local x1, y1, x2, y2 = lord:blade()
    local function cutAt(x, y)
        player.body:setPosition(x, y)
        return lord:bladeHits(player)
    end
    check("his blade cuts in a rush", cutAt((x1 + x2) / 2, y1) and cutAt(x2, y2)
        and (x1 + x2) / 2 < lord.body:getX() - lord.width / 2 - player.width / 2)
    check("not past its tip or over it", not cutAt(x2 - player.width, y2) and not cutAt(x2, y2 - player.height))
    -- His leap comes down where his player was, and hits only who is still there
    local floor = lord:floorY()
    local downAt = nil      -- His sword's angle just before he lands
    local movedOn, lasted = 0, 0        -- The last step he moved forward in, and the one he landed in
    local function leapAt(away)
        lord.body:setPosition(lord.altarX + 6 * TILE_SIZE, floor - lord.height / 2)
        lord.body:setLinearVelocity(0, 0)
        player.body:setPosition(lord.altarX - 2 * TILE_SIZE, floor - player.height / 2 - 1)
        player.body:setLinearVelocity(0, 0)
        player.movement.pushX, player.contactImmunity, player.hpBar.currentHP = 0, 0, player.hpBar.maxHP
        lord.spot = player.body:getX()
        lord:leap()
        for i = 1, 200 do
            if i == 40 and away then
                player.body:setPosition(lord.spot + 4 * TILE_SIZE, player.body:getY())
            end
            manageHitbox()
            p_world:update(1 / 60)
            local angle = lord:swordAngle()
            lord:update(1 / 60)
            movedOn = lord.state ~= "leap" and movedOn or math.abs(lord.body:getLinearVelocity()) > 1 and i or movedOn
            lasted = i
            if lord.state ~= "leap" then
                downAt = angle
                break
            end
        end
        return player.hpBar.currentHP < player.hpBar.maxHP
    end
    leapAt(false)
    check("a wall in the way doesnt hold him in the air", lord.state == "land" and math.abs(lord:floorY() - floor) < 4,
        (floor - lord:floorY()) / TILE_SIZE)
    for step = 1, 60 * (LORD_WALL_TIME + 1) do spells:update(1 / 60) end        -- That was his last one
    check("his leap hits who stays", leapAt(false))
    check("he moves forward until he lands", lasted - movedOn <= 4, lasted - movedOn .. " steps")
    check("his sword is all the way down before he lands", downAt ~= nil and math.abs(downAt - 2.1) < 0.01, downAt)
    -- His back bends through it, and wherever he is placed again(see Smoothing) his sword stays in his hands
    local Humanoid = require "animations.humanoid"
    local bent = lord.bend.lean
    lord:updateAnimation(1 / 60, false)
    Humanoid.place(lord.anim, 0, 0, lord.height)
    lord.anim.actor:Update(0)
    local bones = lord.anim.actor:GetTransformer()
    local handX, handY = unpack(bones.TransformWorld.right_hand.translation)
    local shoulderX, shoulderY = lord:shoulder()
    check("he bends over his sword", bent > 0.4 and math.abs(handX - (shoulderX - lord.body:getX()) / LORD_SIZE) < 2, handX)
    check("he lands where they were", lord.state == "land" and math.abs(lord.body:getX() - lord.spot) < TILE_SIZE
        and math.abs(lord:floorY() - floor) < 4, (lord.body:getX() - lord.spot) / TILE_SIZE)
    check("not who runs from under him", not leapAt(true))
    -- His fires: the first row has one where his player stood, the second one is between them, none in the walls
    lord.spot, lord.state = lord.altarX, "fires"
    local one = lord:fireSpots()
    lord.state = "firesTwo"
    local two = lord:fireSpots()
    check("his fires fill the hall in two rows", #one >= 5 and #two >= 5
        and math.abs(math.abs(two[1] - one[1]) - LORD_FIRE_GAP * TILE_SIZE / 2) < 1)
    check("none in its walls", math.abs(one[1] - lord.altarX) + LORD_FIRE_WIDTH / 2 <= lord.arena * TILE_SIZE)
    local function burnsAt(x)
        lord.state, lord.rushed = "burnOne", {}
        player.contactImmunity, player.hpBar.currentHP = 0, player.hpBar.maxHP
        player.body:setPosition(x, floor - player.height / 2 - 1)
        lord:burn()
        return player.hpBar.currentHP < player.hpBar.maxHP
    end
    check("a fire burns, between two is safe", burnsAt(lord.spot) and not burnsAt(lord.spot + LORD_FIRE_GAP * TILE_SIZE / 2))
    local seer = ENTITY_REGISTRY.KnightLord:new(lord.body:getX(), lord.body:getY())
    seer:applyNetState(lord:netState())
    check("a copy shows his fires in the same places", #seer:fireSpots() == #one and math.abs(seer:fireSpots()[1] - one[1]) < 1)
    seer:destroy()
    -- He cuts again at whoever is near, on either side, twice and three times at low health
    lord.cuts = 1
    player.body:setPosition(lord.body:getX() + 2 * TILE_SIZE, player.body:getY())
    local behind = lord:cutsAgain(player)
    lord.cuts = 2
    local third = lord:cutsAgain(player)
    lord.hpBar.currentHP = lord.hpBar.maxHP * 0.4
    check("he cuts again, a third time at low health", behind and not third and lord:cutsAgain(player))
    player.body:setPosition(lord.body:getX() + 6 * TILE_SIZE, player.body:getY())
    check("not at who got away", not lord:cutsAgain(player))
    player.movement.pushX = 0
    stand(40, 20)
    lord:rest()
    lord.called = false
    lord.hpBar.currentHP = lord.hpBar.maxHP * 0.4
    fight(15)
    check("he calls two knights, once", lord.called and #lord.knights == 2 and seen.call)
    for i, knight in ipairs(lord.knights) do
        -- Damage it takes to beat one with its shield down: far less than him, whatever level it rolled
        knight.statsDirty = true
        knight:update(0)
        local takes = knight.hpBar.maxHP / (1 - knight:damageReduction())
        check("a knight he calls is much weaker than him", takes < LORD_HP / 3, knight.name .. " " .. takes)
    end
    local cut = require("forms.form"):new(lord)
    check("his spells pass through his knights, not others", cut:isCaster(lord.knights[1]) and cut:isCaster(lord.knights[2])
        and not cut:isCaster(ENTITY_REGISTRY.ShieldKnight:new(0, 0)) and not cut:isCaster(player))
    check("who arent the castle's guards", lord.knights[1].structureId == nil and lord.knights[1].spawned)
    local shown = ENTITY_REGISTRY.KnightLord:new(0, 0)
    shown:applyNetState(lord:netState())
    shown:remoteUpdate(1 / 60)
    check("a copy of him shows his state", shown.state == lord.state and shown.side == lord.side)
    shown:destroy()

    -- Leaving puts him back on the throne, and his knights are gone
    local called = lord.knights[1]
    stand(47, 20)
    -- One of his walls still up between them: he only sees the player once it is gone. He and his knights stand on the
    -- other side of the player, a wall leaves a gap where a body is
    for i, each in ipairs({lord, lord.knights[1], lord.knights[2]}) do
        if not each.body:isDestroyed() then
            each.body:setPosition(player.body:getX() - 3 * TILE_SIZE, player.body:getY())
        end
    end
    lord.side = 1
    lord:raiseWall(player)
    lord:leave()
    check("he sits down again", throne:taken() and called.body:isDestroyed())
    throne:update(0)
    check("his wall hides the player", throne:taken())
    for step = 1, 60 * (LORD_WALL_TIME + 1) do spells:update(1 / 60) end
    throne:update(0)
    lord = Structures.bossOf(found.id)
    lord:damage(1e6, nil, nil, player)
    check("beating him opens the glyph for good", Structures.isCleared(found.id) and not throne:taken() and player.knowledge.guides.Block)
    for step = 1, 150 do if not lord.body:isDestroyed() then lord:update(1 / 60) end end
    throne:update(0)
    check("he doesnt come back", Structures.bossOf(found.id) == nil and lord.body:isDestroyed())
    uihandler = realUi
    initVars()
end


function Tests.phoenix()
    section = "phoenix"
    -- The Ice Phoenix, its fortress and its egg(see entities/icePhoenix, structures/phoenixFortress)
    local Structures = require "world_utils.structures"
    local Biomes = require "world_utils.biomes"
    local Inventories = require "items.inventories"
    local Crafting = require "items.crafting"
    local Players = require "entities.players"
    local Flora = require "world_utils.flora"
    local WeatherSync = require "network.weatherSync"
    local Phoenix = ENTITY_REGISTRY.IcePhoenix

    initVars()
    local player = Players.localPlayer
    local realUi = uihandler
    uihandler = {toast = function() end}

    local seedKept, def = map.seed, nil
    for i, each in ipairs(STRUCTURE_REGISTRY) do
        if each.name == "PhoenixFortress" then def = each end
    end

    -- Where it stands, over a few seeds
    local near, inSnow, worst = 0, true, 0
    local began = os.clock()
    for seed = 1, 6 do
        map.seed = seed * 7919
        local found = Structures.nearest("PhoenixFortress", 0)
        if found ~= nil then
            near = near + 1
            worst = math.max(worst, math.abs(found.tx))
            inSnow = inSnow and Biomes.surface(found.tx + 22, map.seed, map.settings).name == "Snow"
        end
    end
    print("  fortress: " .. near .. " of 6 seeds, the furthest " .. worst .. " tiles away, "
        .. math.floor((os.clock() - began) * 1000 / 6) .. " ms to look for one")
    check("most worlds have one", near >= 5, near)
    check("always in the tundra", inSnow)
    map.seed = seedKept
    local found = Structures.nearest("PhoenixFortress", 0)
    if found == nil then        -- This world has no tundra near its start
        map.seed = 7919
        found = Structures.nearest("PhoenixFortress", 0)
    end
    check("rows are one width", (function()
        for i, row in ipairs(def.blueprint) do if #row ~= 44 then return false end end
        return true
    end)())
    check("its ground row is its last", def.ground == #def.blueprint)
    check("mage towers dont teach Frost with one", Structures.bossRunes().Frost == true)
    check("its guards are strong anywhere", Structures.level(found) >= PHOENIX_GUARD_LEVEL)
    local real = true
    for i, entry in ipairs(def.loot[1].always) do real = real and ITEM_REGISTRY[entry[1]] ~= nil end
    for i, pool in ipairs(def.loot[1].pools) do
        for j, entry in ipairs(pool) do real = real and ITEM_REGISTRY[entry[1]] ~= nil end
    end
    check("its loot is real items", real)

    -- The climb: from the doors to under the gate, a jump of at most 3 up and 3 across at a time
    local function solidAt(c, r)
        local char = (def.blueprint[r + #def.blueprint - 50] or ""):sub(c, c)
        return char == "I" or char == "i" or char == "l" or char == "H"
    end
    local function stand(c, r) return r > 2 and solidAt(c, r) and not solidAt(c, r - 1) and not solidAt(c, r - 2) and c >= 15 and c <= 31 end
    local reached, queue = {}, {{15, 50}}
    reached["15,50"] = true
    local highest = 50
    while #queue > 0 do
        local at = table.remove(queue)
        highest = math.min(highest, at[2])
        for dc = -3, 3 do
            for dr = -3, 6 do
                local c, r = at[1] + dc, at[2] + dr
                -- Straight up to its height first, then across: both have to be open
                local open = stand(c, r) and not reached[c .. "," .. r]
                for row = r - 2, at[2] - 1 do open = open and not solidAt(at[1], row) end
                for column = math.min(at[1], c), math.max(at[1], c) do
                    open = open and not solidAt(column, math.min(r, at[2]) - 1) and not solidAt(column, math.min(r, at[2]) - 2)
                end
                if open then
                    reached[c .. "," .. r] = true
                    table.insert(queue, {c, r})
                end
            end
        end
    end
    check("the tower can be climbed to its gate", highest == 17, highest)

    -- Nests: some pines have one, its egg can be taken once
    local nests = 0
    for i = 0, 99 do
        for up = 0, 8 do
            for dx = -2, 2 do
                nests = nests + (Flora.SPECIES.Pine.shape(dx, up, 7, i / 100) == "nest" and 1 or 0)
            end
        end
    end
    check("nests are in some pines, one each", nests == math.floor(NEST_CHANCE * 100 + 0.5), nests)
    local mx, my = map.center.x + 5, map.center.y + 40
    map:set(mx, my, map:newBlock("BirdNest", mx, my))
    map:get(mx, my):interact(player)
    check("a nest gives its egg", Inventories.count(player.inventory, "Egg") == 1 and map:get(mx, my).name == "PineLeaves")
    check("snow can be carried", map:newBlock("Snow", mx, my):dropItem() == "Snow")
    local recipe
    for i, each in ipairs(RECIPE_REGISTRY) do if each.output == "FrozenEgg" then recipe = each end end
    check("the Frozen Egg is made by hand", recipe ~= nil and recipe.station == nil and #recipe.inputs == 3)

    -- Counted in rows up from its bottom, a roof can be higher
    local top = found.ty + found.h - 50
    -- The hall: closed until the guards are dead
    local floor = (top + 13) * TILE_SIZE
    local altarX = (found.tx + 21.5) * TILE_SIZE
    local function blockAt(c, r) return map:get(found.tx + c + map.center.x + 1, map.center.y + 1 - (top + r)) end
    local function near(c, r)
        player.body:setPosition((found.tx + c + 0.5) * TILE_SIZE, (top + r) * TILE_SIZE)
        manageHitbox()
    end
    for r = 48, 4, -8 do near(22, r) end
    local altar, gate = blockAt(21, 12), blockAt(28, 13)
    check("the altar, the gate and the glyph are there", altar and altar.name == "SummoningAltar" and gate and gate.name == "LairGate"
        and (blockAt(0, 11) or {}).rune == "Frost")
    check("two kinds of chest", (blockAt(16, 24) or {}).name == "IronChest" and (blockAt(29, 18) or {}).name == "ArcaniteChest"
        and Inventories.count(blockAt(29, 18).inventory, "ArcaniteBar") > 0)
    local loaded = map:blockOfEntry(require("world_utils.map").blockEntry(gate), gate.mx, gate.my)
    check("a saved gate keeps its lair", loaded.lairId == found.id)
    local waiting = 0       -- Only its own, another structure can be near
    for i, guard in ipairs(map.pendingGuards) do waiting = waiting + (guard.id == found.id and 1 or 0) end
    check("every guard waits to spawn", waiting == def.guardCount and def.guardCount == 9, waiting)
    Structures.spawnGuards()
    local guards = {}
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.structureId == found.id then table.insert(guards, enemy) end
    end
    gate:update(0)
    check("the gate is closed", #guards == 9 and blockAt(28, 13) == gate and gate:tooltip():find("9 guards") ~= nil)
    for i, guard in ipairs(guards) do
        if i == 9 then
            gate:update(0)
            check("one guard still holds it", blockAt(28, 13) == gate)
        end
        guard:damage(1e6, nil, nil, player)
    end
    check("the guards dont clear the lair", Structures.guardsLeft(found.id) == 0 and not Structures.isCleared(found.id))
    for c = 27, 30 do blockAt(c, 13):update(0) end
    check("the gate opens", blockAt(27, 13) == nil and blockAt(30, 13) == nil)
    -- A joined computer hears about it
    local told = Structures.lairStates()
    local mine = map.structures
    map.structures = {}
    WeatherSync.apply({time = map.time, lairs = told})
    check("a joined computer knows its guards", Structures.guardsLeft(found.id) == 0 and map.structures[found.id] ~= nil and not Structures.isCleared(found.id))
    check("bad lair news is ignored", pcall(Structures.applyLairStates, {a = 1, b = {}, [3] = {1, 2}}) and map.structures.b == nil)
    map.structures = mine

    -- Calling it
    near(16, 11)
    Inventories.add(player.inventory, "FrozenEgg", 1)
    altar:interact(player)
    local phoenix = altar:bossHere()
    check("the Frozen Egg calls the phoenix", phoenix ~= nil and phoenix.name == "IcePhoenix")
    check("the way in is sealed", (blockAt(28, 13) or {}).name == "LairSeal")

    -- A whole fight: all three attacks, it hurts, it stays in its hall
    local seen, hurtBy, out = {}, 0, 0
    local function fight(seconds)
        for step = 1, 60 * seconds do
            -- Far more health than a player has, dying would end the fight
            hurtBy = hurtBy + math.max(0, 1e5 - player.hpBar.currentHP) * (step > 1 and 1 or 0)
            player.hpBar.currentHP = 1e5
            player.statuses = nil
            manageHitbox()
            p_world:update(1 / 60)
            phoenix:update(1 / 60)
            spells:update(1 / 60)
            seen[phoenix.state] = true
            local x, y = phoenix.body:getWorldCenter()
            out = math.max(out, math.abs(x - altarX) / TILE_SIZE, (y - floor) / TILE_SIZE + 15, (floor - 11 * TILE_SIZE - y) / TILE_SIZE + 20)
            if phoenix.state == "icicles" then
                for i, mark in ipairs(phoenix.marks) do     -- The hall is vaulted: rock over every one, air under it
                    local mx, my = math.floor(mark.x / TILE_SIZE) + map.center.x + 1, map.center.y + 1 - math.floor(mark.y / TILE_SIZE + 0.5)
                    seen.ceiling = seen.ceiling ~= false and map:isSolid(mx, my + 1) and not map:isSolid(mx, my)
                end
            end
        end
    end
    local startX, startY = player.body:getPosition()
    fight(40)
    for try = 1, 6 do
        -- Chance kept an attack back, or knocked the player out of its reach: back to the start and on with the fight
        if seen.dive and seen.volley and seen.icicles and seen.closing and seen.gale and seen.spent and seen.ceiling ~= nil then break end
        player.body:setPosition(startX, startY)
        fight(20)
    end
    check("it dives, shoots and drops icicles", seen.dive and seen.volley and seen.icicles)
    check("its ring closes and its wind blows", seen.closing and seen.gale and seen.spent)
    check("icicles grow on the ceiling", seen.ceiling)
    check("its attacks hurt", hurtBy > 0, hurtBy)
    check("it stays in its hall", out < 20, out)
    local x1 = Phoenix.divePoint({0, 0, 10, 5}, 0)
    local mid, low = Phoenix.divePoint({0, 0, 10, 5}, 0.5)
    check("a dive goes through its player and up again", x1 == 0 and mid == 5 and low == 5 and select(2, Phoenix.divePoint({0, 0, 10, 5}, 1)) == 0)

    -- The new attacks can be dodged by walking, after a moment to see them, and hit who stands still
    local function walkFrom(start, begin, goal)
        -- True when a player that walks to goal(phoenix) gets hit before it rests. Under half health when low
        phoenix:rest()
        near(start, 11)
        player.body:setPosition(player.body:getX(), floor - player.height / 2 - 1)
        player.body:setLinearVelocity(0, 0)
        player.movement.pushX, player.contactImmunity, player.statuses = 0, 100, nil
        player.hpBar.currentHP = 1e5
        phoenix.body:setPosition(altarX, floor - PHOENIX_HEIGHT * TILE_SIZE)
        phoenix.wave = 0
        begin()
        local before, state, waited, touched = 0, phoenix.state, 0, false
        for step = 1, 60 * 8 do
            waited = waited + 1 / 60
            if goal ~= nil and waited > 0.35 then
                local x = player.body:getX()
                local to = goal()
                if to ~= nil then
                    player.body:setPosition(x + math.max(-1, math.min(1, to - x)) * BASE_MOVE_SPEED * 0.9 / 60, player.body:getY())
                end
            end
            if goal == nil then
                player.body:setPosition((found.tx + start + 0.5) * TILE_SIZE, player.body:getY())
            end
            phoenix:update(1 / 60)
            touched = touched or player.hpBar.currentHP < 1e5
            if phoenix.state ~= state and (phoenix.state == "ring" or phoenix.state == "chill") then waited = 0 end
            state = phoenix.state
            if state == "rest" or state == "spent" then break end
        end
        return touched
    end
    local function throughGap()
        local ring = phoenix.rings[1]
        return ring and ring.x + ring.gap * 2.5 * TILE_SIZE
    end
    local function behindPillar()
        local pillar = phoenix.pillars[1]
        return pillar and pillar.x + phoenix.wind * 1.2 * TILE_SIZE
    end
    local function ring() phoenix:hangRings(1.05) end
    local function gale() phoenix:raisePillars() end
    for i, health in ipairs({1, 0.4}) do
        phoenix.hpBar.currentHP = phoenix.hpBar.maxHP * health
        local when = health < 0.5 and " under half health" or ""
        local caught, dodged = 0, 0
        for try = 1, 6 do
            local start = 8 + try * 4
            caught = caught + (walkFrom(start, ring) and 1 or 0)
            dodged = dodged + (walkFrom(start, ring, throughGap) and 0 or 1)
        end
        check("the ring hits who stays" .. when, caught == 6, caught)
        check("and not who goes through its gap" .. when, dodged == 6, dodged)
        dodged = 0
        for try = 1, 6 do
            dodged = dodged + (walkFrom(8 + try * 4, gale, behindPillar) and 0 or 1)
        end
        check("the wind doesnt reach behind a pillar" .. when, dodged == 6, dodged)
        check("it hits everywhere else" .. when, walkFrom(6, gale, function() return phoenix.pillars[1] and phoenix.pillars[1].x - phoenix.wind * 3 * TILE_SIZE end))
    end
    phoenix.hpBar.currentHP = phoenix.hpBar.maxHP
    player.contactImmunity = 0

    -- Two players side by side still have room between the icicles
    near(16, 11)
    local friend = require("entities.player"):new(player.body:getX() + 40, player.body:getY(), "Bo")
    Players.add(friend, false)
    phoenix.wave = 0
    phoenix:growIcicles()
    local closest = math.huge
    for i, a in ipairs(phoenix.marks) do
        for j = i + 1, #phoenix.marks do closest = math.min(closest, math.abs(a.x - phoenix.marks[j].x)) end
    end
    check("icicles leave room to stand", #phoenix.marks >= 5 and closest >= 2 * TILE_SIZE, closest / TILE_SIZE)
    Players.remove(friend)

    -- Fire hurts it, Frost hardly
    phoenix.statuses = nil
    phoenix:rest()
    local function hit(kind)
        local before = phoenix.hpBar.currentHP
        phoenix:damage(10, nil, kind)
        return before - phoenix.hpBar.currentHP
    end
    phoenix.hpBar.currentHP = phoenix.hpBar.maxHP
    local plain = hit()
    check("weak to Fire, strong against Frost", hit("Fire") > plain and hit("Frost") < plain)

    -- The egg: once out of health, hatching with less every time
    phoenix:damage(1e6, nil, nil, player)
    check("it falls as an egg", phoenix:isEgg() and phoenix.dying == nil and phoenix.hpBar.currentHP == PHOENIX_EGG_HP and phoenix.contactDamage == 0)
    phoenix.statuses = {burn = {dps = 1, time = 9, tick = 0, burning = 0, duration = 9, kindle = 0, spread = 0, critChance = 0, critMultiplier = 1}}
    local before = spells
    fight(3)
    check("the egg lies on the floor", math.abs(phoenix:floorY() - floor) < 4, phoenix:floorY() - floor)
    check("it starts without a burn", phoenix.statuses == nil or phoenix.statuses.burn == nil)
    check("the egg can be hurt", hit() == 10)
    phoenix.statsDirty = true
    fight(PHOENIX_EGG_TIME - 3 + 0.2)
    check("left alone it hatches with half its health", not phoenix:isEgg() and phoenix.hpBar.maxHP == PHOENIX_HP
        and math.abs(phoenix.hpBar.currentHP - PHOENIX_HP * PHOENIX_REBIRTH) < 1, phoenix.hpBar.currentHP)
    phoenix:damage(1e6)
    fight(PHOENIX_EGG_TIME + 0.2)
    check("the next time with a quarter", math.abs(phoenix.hpBar.currentHP - PHOENIX_HP * PHOENIX_REBIRTH ^ 2) < 1, phoenix.hpBar.currentHP)

    -- A copy on a joined computer
    phoenix.state, phoenix.clock, phoenix.marks, phoenix.path = "aim", 0.4, {{x = 10, y = 20}}, {1, 2, 3, 4}
    local copy = Phoenix:new(0, 0)
    copy:applyNetState(phoenix:netState())
    copy:remoteUpdate(0.1)
    phoenix.rings, phoenix.pillars, phoenix.wind = {{x = 5, y = 6, gap = -1}}, {{x = 7, y = 8}}, -1
    copy:applyNetState(phoenix:netState())
    check("a copy shows its ring, pillars and wind", copy.rings[1].gap == -1 and copy.pillars[1].x == 7 and copy.wind == -1)
    for i, state in ipairs({"ring", "closing", "chill", "gale"}) do
        copy.state = state
        check("a copy draws its " .. state, pcall(copy.drawTells, copy))
    end
    copy.state = "aim"
    check("a copy shows its marks and dive", copy.state == "aim" and copy.marks[1].y == 20 and copy.path[4] == 4)
    check("bad data is ignored", pcall(function() copy:applyNetState({marks = {1, {"a"}}, path = {1, "x"}, pose = {}}) end)
        and #copy.marks == 0 and copy.path == nil)
    copy.body:destroy()

    -- Beaten: only by breaking the egg
    phoenix:damage(1e6, nil, nil, player)
    check("the lair is still closed", not Structures.isCleared(found.id))
    phoenix:damage(1e6, nil, nil, player)
    check("breaking the egg beats it and clears the lair", phoenix.dying ~= nil and Structures.isCleared(found.id))
    blockAt(28, 13):update(0)
    check("the way out opens", blockAt(28, 13) == nil)
    uihandler = realUi
    initVars()
end


function Tests.storm()
    section = "storm"
    -- Weather(see world_utils/weather), the storm altar and the Storm Elemental
    local Weather = require "world_utils.weather"
    local WeatherSync = require "network.weatherSync"
    local WorldClock = require "world_utils.worldClock"
    local Structures = require "world_utils.structures"
    local Statuses = require "magic.statuses"
    local Knowledge = require "magic.knowledge"
    local Players = require "entities.players"
    local Player = require "entities.player"

    initVars()
    -- The schedule: from the seed, a clear first day, two storms every five days
    local length = WorldClock.dayLength()
    local storms, worstGap, last = 0, 0, 0
    for day = 0, 199 do
        if Weather.dayKind(day) == "storm" then
            storms, worstGap, last = storms + 1, math.max(worstGap, day - last), day
        end
    end
    check("the first day is clear", Weather.dayKind(0) == nil)
    check("two storms every five days", storms == 80, storms)
    check("never more than five days without one", worstGap <= 5, worstGap)
    local peak, jump, before = 0, 0, 0
    for i = 0, 5 * length do
        local kind, strength = Weather.scheduled(i)
        peak, jump, before = math.max(peak, strength), math.max(jump, math.abs(strength - before)), strength
    end
    check("weather comes and goes slowly", peak == 1 and jump <= 1.01 / WEATHER_FADE, peak .. " / " .. jump)
    map.time, map.forcedWeather = 0, nil
    check("clear skies change nothing", Weather.shade({0.3, 0.6, 0.9})[2] == 0.6)
    map.forcedWeather = "storm"
    check("a storm makes the day darker", Weather.isStorm() and Weather.shade({1, 1, 1})[1] < 0.7)
    WeatherSync.apply({time = 500, hold = 0.5, forced = "rain"})
    check("a joined computer takes the host's clock and weather", map.time == 500 and map.stormHold == 0.5 and map.forcedWeather == "rain")
    WeatherSync.apply({time = 500.2, hold = 0})
    check("a small clock difference is left alone", map.time == 500 and map.forcedWeather == nil)

    -- A flat place in the open: the altar on stone
    local player = Players.localPlayer
    local tx = 30
    local ty = 200
    for column = 0, 70 do
        for row = -45, 6 do
            local mx, my = tx + column + map.center.x + 1 - 35, map.center.y + 1 - (ty + row)
            map:set(mx, my, row >= 0 and map:newBlock("Stone", mx, my) or nil)
        end
    end
    -- Weather.openSky also looks at how deep under the surface a tile is, this pit counts as the surface here
    local Generator = require "world_utils.generator"
    local realSurface = Generator.surfaceRow
    Generator.surfaceRow = function() return ty end
    local function put(name, dx, dy)
        local mx, my = tx + dx + map.center.x + 1, map.center.y + 1 - (ty + dy)
        local block = name and map:newBlock(name, mx, my) or nil
        map:set(mx, my, block)
        if block ~= nil and block.placeParts then block:placeParts() end
        return block
    end
    local floor = ty * TILE_SIZE
    player.body:setPosition((tx - 8) * TILE_SIZE, floor - PLAYER_HEIGHT / 2 - 1)
    manageHitbox()
    for i, cell in ipairs({{-1, -2}, {1, -2}, {-1, -1}, {0, -1}}) do put("ArcaniteStone", cell[1], cell[2]) end
    local rod = put("LightningRod", 0, -2)
    map.forcedWeather = "storm"
    check("four stones arent an altar", not rod:isAltar() and not rod:isReady())
    put("ArcaniteStone", 1, -1)
    check("five stones are", rod:isAltar() and rod:isReady())
    local top = map:get(rod.mx, rod.my + 2)
    check("the rod is 3 tiles high and walk-through", top ~= nil and top:owner() == rod and not map:isSolid(rod.mx, rod.my + 2)
        and map:get(rod.mx, rod.my + 3) == nil and select(2, rod:tip()) < rod.y - 1.9 * TILE_SIZE)
    local loaded = map:newBlock("BlockPart", top.mx, top.my)
    loaded:load(top:saveData())
    check("its parts stay walk-through after loading", loaded.solid == false and loaded:owner() == rod)
    local alone = put("LightningRod", 12, -1)
    put(nil, 12, 0)
    require("blocks.block").fallFrom(alone.mx, alone.my - 1)
    check("it comes down whole without a block under it", map:get(alone.mx, alone.my) == nil and map:get(alone.mx, alone.my + 2) == nil)
    put("Stone", 12, 0)
    map.forcedWeather = "rain"
    check("rain isnt enough", not rod:isReady())
    map.forcedWeather = "storm"
    put("Stone", 0, -12)
    check("a roof stops it", not rod:isReady())
    put(nil, 0, -12)
    local realUi = uihandler
    uihandler = {toast = function() end}
    local function bossHere()
        for i, enemy in ipairs(map.enemies.enemies) do
            if enemy.name == "StormElemental" then return enemy end
        end
    end
    for i = 1, math.floor((STORM_SUMMON_TIME - 0.5) * 60) do rod:update(1 / 60) end
    check("nothing before its time", bossHere() == nil)
    for i = 1, 60 do if bossHere() == nil then rod:update(1 / 60) end end
    local storm = bossHere()
    check("lightning brings the elemental", storm ~= nil and storm.altarX ~= nil)
    check("the rod melts, the stones stay", map:get(rod.mx, rod.my) == nil and map:get(rod.mx, rod.my + 2) == nil and map:get(rod.mx, rod.my - 1).name == "ArcaniteStone")
    map.forcedWeather = nil
    map.time = 0
    for i = 1, 200 do Weather.update(1 / 60) end
    check("it holds the storm", Weather.isStorm())

    -- Its strikes: on a mark, under a roof, and drawn by a rod
    local function strikeAt(x, y)
        player.hpBar.currentHP = player.hpBar.maxHP
        storm.marks, storm.drawn = {{x = x, y = y}}, false
        local grounded = storm:strike()
        return player.hpBar.maxHP - player.hpBar.currentHP, grounded
    end
    local px = player.body:getX()
    check("a strike hurts who stands on it", strikeAt(px, floor) > 0)
    check("and nobody beside it", strikeAt(px + 3 * TILE_SIZE, floor) == 0)
    local Down = Weather.groundUnder(math.floor(px / TILE_SIZE), ty - 1)
    check("it comes down on the ground", Down == ty, Down)
    put("Stone", -9, -6) put("Stone", -8, -6)
    check("a roof takes it", Weather.groundUnder(tx - 9, ty - 1) == ty - 6 and strikeAt(px, floor - 6 * TILE_SIZE) == 0)
    put(nil, -9, -6) put(nil, -8, -6)
    local spare = put("LightningRod", -12, -1)
    local hurt, grounded = strikeAt(px, floor)
    check("a spare rod draws it and melts", grounded and hurt == 0 and map:get(spare.mx, spare.my) == nil)

    -- A whole fight: all three attacks, a stun from a rod, it hurts, and stays around its altar
    storm:rest()
    local health = player.hpBar.maxHP
    player.hpBar.maxHP, player.hpBar.currentHP = 2000, 2000     -- It leaves when its player dies
    local seen, hurtBy, far, wasStunned = {}, 0, 0, false
    for step = 1, 60 * 200 do
        -- 40 seconds, longer when chance kept an attack back
        if step > 60 * 40 and seen.strikes and seen.bolts and seen.dash and seen.linked and seen.spent and seen.stunned then break end
        if player.hpBar.currentHP < player.hpBar.maxHP then
            hurtBy = hurtBy + player.hpBar.maxHP - player.hpBar.currentHP
            player.hpBar.currentHP = player.hpBar.maxHP
        end
        player.body:setX((tx - 8) * TILE_SIZE)       -- Nobody walks it here, a shove would slide it away
        if step == 60 * 15 then put("LightningRod", -10, -1) end
        manageHitbox()
        p_world:update(1 / 60)
        storm:update(1 / 60)
        spells:update(1 / 60)
        seen[storm.state] = true
        far = math.max(far, math.abs(storm.body:getX() - storm.altarX) / TILE_SIZE)
    end
    player.hpBar.maxHP, player.hpBar.currentHP = health, health
    check("it strikes, shoots and dashes", seen.strikes and seen.bolts and seen.dash)
    check("it spins webs and claps", seen.linked and seen.spent)
    check("a rod in the fight stuns it", seen.stunned)
    check("its attacks hurt", hurtBy > 0, hurtBy)
    check("it stays near its altar", far < STORM_ARENA + 18, far)

    -- Its web hits who stands where the lines cross, once, and nobody between them
    local px = (tx - 8) * TILE_SIZE
    local function standAt(across)
        player.hpBar.currentHP, player.movement.pushX = player.hpBar.maxHP, 0
        player.body:setPosition(px + across * TILE_SIZE, floor - player.height / 2 - 1)
        player.body:setLinearVelocity(0, 0)
    end
    local crossed, between = true, true
    for try = 1, 20 do
        standAt(0)
        storm.wave = 0
        storm:spinWeb(player)
        storm:webHits()
        local after = player.hpBar.currentHP
        storm:webHits()
        crossed = crossed and #storm.links == 3 and after < player.hpBar.maxHP and player.hpBar.currentHP == after
        storm.linked = {}
        standAt(try % 2 == 0 and 2.2 or -2.2)
        storm:webHits()
        between = between and player.hpBar.currentHP == player.hpBar.maxHP
    end
    check("its web hits where the lines cross, once", crossed)
    check("there is room between the lines", between)
    local links = storm.links
    -- The wind pulls towards it, then the thunder hits who is close
    standAt(0)
    storm.body:setPosition(px + 4 * TILE_SIZE, floor - 2 * TILE_SIZE)
    storm.gust = 0
    storm:pullIn(0.02)
    check("the wind pulls players in", player.movement.pushX > 0)
    storm:clap()
    check("thunder hits who is close", player.hpBar.currentHP < player.hpBar.maxHP)
    standAt(4 - STORM_CLAP_RADIUS - 1)
    storm:clap()
    check("not who got away", player.hpBar.currentHP == player.hpBar.maxHP)
    -- Under half health: another wave and a second dash
    storm.hpBar.currentHP = storm.hpBar.maxHP
    local waves = storm:waves()
    storm.hpBar.currentHP = storm.hpBar.maxHP * 0.3
    local pick = storm.pickAttack
    storm.pickAttack = function() return "dash" end
    storm:nextAttack(player)
    storm.pickAttack = pick
    check("it does more under half health", storm:waves() == waves + 1 and storm.state == "aim" and storm.dashes == 1)
    storm.hpBar.currentHP = storm.hpBar.maxHP
    storm.links = links

    -- A copy on a joined computer: the same pose, marks, trail and web
    storm.state, storm.clock, storm.side = "strikes", 0.5, -1
    storm.marks, storm.trail = {{x = 10, y = 20}}, {{x = 5, y = 6, time = 1}}
    local copy = ENTITY_REGISTRY.StormElemental:new(0, 0)
    copy:applyNetState(storm:netState())
    copy:remoteUpdate(0.1)
    check("a copy shows its marks and trail", copy.state == "strikes" and copy.marks[1].y == 20 and copy.trail[1].time == 1 and copy.side == -1)
    check("and its web", #copy.links == 3 and math.abs(copy.links[1][1] - links[1][1]) <= 1)
    local fine = pcall(function() copy:applyNetState({marks = "x", trail = {1, {"a"}}, links = {3, {1, "a"}}, pose = {}}) end)
    check("bad data is ignored", fine and #copy.marks == 0 and #copy.trail == 0 and #copy.links == 0)
    copy.body:destroy()

    -- Who learns Lightning: everyone that hurt it, by hand, by automaton or by burn, and nobody else
    check("mage towers dont teach it", Structures.bossRunes().Lightning == true)
    local people = {player}
    for i, name in ipairs({"Turret", "Burn", "Watcher"}) do
        people[i + 1] = Player:new(player.body:getX() - i * 20, floor - 60, name)
        Players.add(people[i + 1], false)
    end
    for i, each in ipairs(people) do Knowledge.forget(each.knowledge) end
    storm.fighters, storm.lastHitBy = {}, nil
    storm:damage(5, nil, nil, people[1])
    storm:damage(5, nil, nil, {alliedWithPlayer = true, owner = people[2]})
    storm.statuses = {burn = {dps = 5, time = 2, tick = 0, burning = 0, setBy = people[3], duration = 2, kindle = 0, spread = 0, critChance = 0, critMultiplier = 1}}
    for i = 1, 90 do Statuses.update(storm, 1 / 60) end
    storm.statuses = nil
    check("everyone that hurt it is remembered", storm.fighters[people[1].name] and storm.fighters.Turret and storm.fighters.Burn and not storm.fighters.Watcher)
    people[2]:die()
    storm:damage(1e6, nil, nil, people[1])
    local function learned(who) return Knowledge.knows(who.knowledge, "Lightning") end
    check("they learn Lightning, a fallen one too", learned(people[1]) and learned(people[2]) and learned(people[3]))
    check("a watcher doesnt", not learned(people[4]))
    for i = 1, 60 * (WEATHER_FADE + 1) do Weather.update(1 / 60) end
    check("the storm passes after it", not Weather.isStorm())
    uihandler = realUi
    Generator.surfaceRow = realSurface
    initVars()
end


function Tests.speedups()
    section = "speed-ups"
    local function same(a, b)
        -- Deep compare of plain tables(numbers, strings, booleans, nested tables)
        if type(a) ~= "table" or type(b) ~= "table" then
            return a == b
        end
        for k, v in pairs(a) do if not same(v, b[k]) then return false end end
        for k, v in pairs(b) do if a[k] == nil then return false end end
        return true
    end

    -- The gear automatons give the same with a ready effect list as without(combatStats builds it once)
    local Zombie = require "entities.zombie"
    local guard = setmetatable({wears = {set = "Bone", chance = 1, drop = 0}}, {__index = Zombie})
    guard:rollArmor()
    local worn = equipment({})
    for i, slot in ipairs(ARMOR_SLOTS) do worn[slot.name] = guard.equipment[slot.name] end
    local trinket, offHand
    for name, item in pairs(ITEM_REGISTRY) do
        if type(item) == "table" and item.effect ~= nil then
            if item.trinket and trinket == nil then trinket = name end
            if item.offHand ~= nil and offHand == nil then offHand = name end
        end
    end
    worn[ACCESSORY_SLOTS[1].name] = trinket and {item = trinket, count = 1} or false
    worn.offHand = offHand and {item = offHand, count = 1} or false
    local effects = Equipments.effects(worn)
    check("the test gear has effects", #effects >= 2, #effects)
    check("stats are the same", same(Equipments.stats(worn), Equipments.stats(worn, effects)))
    check("defense is the same", Equipments.defense(worn) == Equipments.defense(worn, effects))
    check("resistances are the same", same(Equipments.resistances(worn), Equipments.resistances(worn, effects)))
    check("the mana shield is the same", Equipments.manaShield(worn) == Equipments.manaShield(worn, effects))
    check("flags are the same", Equipments.has(worn, "echoSight") == Equipments.has(worn, "echoSight", effects))
    local a, b = Equipments.casting(worn), Equipments.casting(worn, effects)
    check("casting is the same", a.manaCost == b.manaCost and a.cooldown == b.cooldown and a.complexity == b.complexity
        and a.manaRegen == b.manaRegen and a.castSlots == b.castSlots and #a.spells == #b.spells)

    -- A Frost hit marks the stats to recompute only when it changes the slow
    local Statuses = require "magic.statuses"
    local Elements = require "magic.elements"
    local target = {statuses = {}, damageReduction = function() return 0 end}
    local values = Elements.valuesFor({Frost = 1})
    Statuses.apply(target, values)
    check("the first Frost hit marks the stats", target.statsDirty == true)
    target.statsDirty = false
    Statuses.apply(target, values)
    check("the same slow again doesnt", target.statsDirty == false)
    Statuses.apply(target, Elements.valuesFor({Frost = 2}))
    check("a stronger slow does", target.statsDirty == true)

    -- A body's kept draw order is what a fresh sort gives, after its layers or flip change
    local Humanoid = require "animations.humanoid"
    local actor = Humanoid.build(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_SKIN).actor
    local function names(list)
        local out = {}
        for i, entry in ipairs(list) do out[i] = entry[1] .. "/" .. entry[2] .. "/" .. entry[3] end
        return table.concat(out, ",")
    end
    local function fresh()
        local kept = actor.keptRenderOrder
        actor.keptRenderOrder = nil
        local list = names(actor:GetAttachmentRenderOrder())
        actor.keptRenderOrder = kept
        return list
    end
    local first = actor:GetAttachmentRenderOrder()
    check("nothing changed, the same list is given", rawequal(first, actor:GetAttachmentRenderOrder()))
    local boneName, attachName = first[1][1], first[1][2]
    actor:GetAttachment(boneName, attachName):SetLayerOffset(100)
    check("after a layer change it matches a fresh sort", names(actor:GetAttachmentRenderOrder()) == fresh())
    actor:GetTransformer().FlipH = not actor:GetTransformer().FlipH
    check("after a flip it matches a fresh sort", names(actor:GetAttachmentRenderOrder()) == fresh())

    -- An enemy works out its bones when it is drawn, the same as working them out in its update
    local body = Humanoid.build(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_SKIN)
    local fake = setmetatable({anim = body, poseStale = true}, {__index = Zombie})
    body.actor:GetTransformer():GetRoot().translation = {40, 30}
    local canvas = love.graphics.newCanvas(8, 8)
    love.graphics.setCanvas(canvas)
    fake:draw()
    love.graphics.setCanvas()
    local drawn = body.actor:GetTransformer().TransformWorld
    local x1 = drawn and drawn[first[1][1]] and drawn[first[1][1]].translation[1]
    body.actor:Update(0)
    local x2 = body.actor:GetTransformer().TransformWorld[first[1][1]].translation[1]
    check("drawing works out the bones", fake.poseStale == false and x1 ~= nil and x1 == x2, tostring(x1) .. " " .. tostring(x2))
end


function Tests.players()
    section = "players"
    -- The list of players(see entities/players), with stand-ins that only have a position and a death state
    local Players = require "entities.players"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x, y, dead)
        return {body = {getWorldCenter = function() return x, y end}, isDead = function() return dead == true end}
    end
    Players.reset()
    local a, b, c = at(0, 0), at(100, 0), at(30, 0, true)
    Players.add(a)
    Players.add(b)
    Players.add(c)
    check("the first player added is local", Players.localPlayer == a)
    check("all players are listed", #Players.all == 3)
    check("isPlayer knows every player", Players.isPlayer(b) and not Players.isPlayer(at(0, 0)))
    check("alive leaves out the dead", #Players.alive() == 2)
    local near, d = Players.nearest(80, 0)
    check("nearest finds the closest living player", near == b and d == 20, tostring(d))
    check("nearest skips the dead", Players.nearest(31, 0) == a)
    check("nearest takes a filter", Players.nearest(80, 0, function(p) return p ~= b end) == a)
    Players.add(at(5, 5), true)
    check("a player can be named local", Players.localPlayer == Players.all[4])
    Players.remove(Players.all[4])
    check("removing the local player picks another", Players.localPlayer == a and #Players.all == 3)
    Players.reset()
    check("reset empties the list", #Players.all == 0 and Players.localPlayer == nil and Players.nearest(0, 0) == nil)
    Players.all, Players.localPlayer = keptAll, keptLocal
    check("there is no global player, only the players list", rawget(_G, "player") == nil)
    check("reading the old global player says so", not pcall(function() return _G.player end))
end


function Tests.anchors()
    section = "anchors"
    -- The world stays loaded and alive around every player(multiplayer step 3), with stand-in players and map
    local Players = require "entities.players"
    local Map = require "world_utils.map"
    local Spawner = require "world_utils.spawner"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x, y)
        return {body = {getWorldCenter = function() return x, y end}, isDead = function() return false end}
    end
    -- Love x of the second player: a gap between the two players far from both of them
    local far = (CHUNK_UNLOAD_DISTANCE * 2 + 3) * CHUNK_SIZE * TILE_SIZE
    local a, b = at(0, 0), at(far, 0)
    Players.reset()
    Players.add(a)
    Players.add(b)
    local owners, released = {}, {}
    local stub = {center = {x = 0, y = 0},
        updateHitboxes = function(self, x1, y1, x2, y2, owner) owners[owner] = {x1, x2} end,
        releaseHitboxes = function(self, owner) released[owner] = true end}
    with({map = stub}, function()
        manageHitbox()
        check("each player gets a hitbox area", owners[a] ~= nil and owners[b] ~= nil)
        check("the areas are around each player", owners[b] ~= nil and owners[b][1] > owners[a][2])

        local chunks = Map.playerChunks()
        check("playerChunks has a chunk for each player", #chunks == 2 and chunks[2][1] > chunks[1][1])
        check("a chunk by the first player is near", Map.nearAnyChunk(chunks[1][1], chunks[1][2], chunks))
        check("a chunk by the second player is near", Map.nearAnyChunk(chunks[2][1] + 1, chunks[2][2], chunks))
        local between = math.floor((chunks[1][1] + chunks[2][1]) / 2)
        check("a chunk between them, far from both, is not", not Map.nearAnyChunk(between, chunks[1][2], chunks))
        check("with no players nothing is near", not Map.nearAnyChunk(0, 0, {}))

        Players.remove(b)
        check("a player leaving lets go of its hitbox area", released[b] == true and not released[a])
    end)

    -- Spawned enemies stay while any player is near, go when far from all of them
    Players.reset()
    Players.add(a)
    Players.add(b)
    local destroyed = {}
    local function enemy(x)
        local e = {spawned = true, body = {getWorldCenter = function() return x, 0 end}, isAwake = function() return false end}
        e.destroy = function() destroyed[e] = true end
        return e
    end
    local byB, byNone = enemy(far + TILE_SIZE), enemy(far / 2)
    local list = {enemies = {byB, byNone}}
    with({map = {enemies = list}}, function()
        Spawner.despawn(DESPAWN_TIME + 1)
        check("an enemy by the second player stays", not destroyed[byB])
        check("the test enemy is far from both players", far / 2 > DESPAWN_DISTANCE * TILE_SIZE)
        check("an enemy far from every player goes", destroyed[byNone] == true)
    end)
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.foes()
    section = "foes"
    -- Enemies pick the player they are after(multiplayer step 4, see Enemy:foe), with stand-in players
    local Players = require "entities.players"
    local Enemy = require "entities.enemy"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x)
        local p = {x = x, dead = false}
        p.body = {getWorldCenter = function() return p.x, 0 end}
        p.isDead = function() return p.dead end
        return p
    end
    local a, b = at(0), at(100)
    Players.reset()
    Players.add(a)
    Players.add(b)
    local ex = 80
    local enemy = setmetatable({body = {getWorldCenter = function() return ex, 0 end}}, {__index = Enemy})
    check("it goes after the nearest player", enemy:foe() == b)
    ex = 10
    check("it keeps that player for a while", enemy:foe() == b)
    enemy.retargetAt = 0
    check("then looks for the nearest again", enemy:foe() == a)
    enemy.retargetAt = math.huge
    a.dead = true
    check("its player dying makes it pick a living one at once", enemy:foe() == b)
    b.dead = true
    check("with nobody alive it keeps the one it had", enemy:foe() == b)
    a.dead, b.dead = false, false
    Players.remove(b)
    check("its player leaving makes it pick another", enemy:foe() == a)
    local saved = plainCopy({foePlayer = a, retargetAt = 5, hp = 3})
    check("the player it is after isnt saved with it", saved.foePlayer == nil and saved.retargetAt == nil and saved.hp == 3)
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.credit()
    section = "credit"
    -- Kill and clear experience goes only to the player who earned it(multiplayer step 5), with stand-in players
    local Players = require "entities.players"
    local Entity = require "entities.entity"
    local Levels = require "components.stats.levels"
    local Structures = require "world_utils.structures"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x)
        return {body = {getWorldCenter = function() return x, 0 end}, isDead = function() return false end}
    end
    local a, b = at(0), at(100)
    Players.reset()
    Players.add(a)
    Players.add(b)
    local gained = {}
    local realGain = Levels.gain
    Levels.gain = function(who, amount) gained[who] = (gained[who] or 0) + amount end
    local function victim(x)
        return setmetatable({hpBar = {currentHP = 3, maxHP = 3}, xpReward = 2, level = 1,
            body = {getWorldCenter = function() return x or 0, 0 end},
            damageReduction = function() return 0 end, selfHit = function() end, die = function() end}, {__index = Entity})
    end
    local ok, err = pcall(function()
        victim():damage(10, nil, nil, b)
        check("only the killer gets the kill's XP", gained[b] == 2 and gained[a] == nil)
        gained = {}
        local burning = victim(0)
        burning.lastHitBy = b
        burning:damage(10)
        check("a burn that kills counts for the player who last hit it", gained[b] == 2 and gained[a] == nil)
        gained = {}
        local turretKill = victim(0)
        turretKill.lastHitBy = b
        turretKill:damage(10, nil, nil, {alliedWithPlayer = true})
        check("an automaton's kill counts for the player who last hit it", gained[b] == 2 and gained[a] == nil)
        gained = {}
        victim(90):damage(10)
        check("with nobody known the nearest player gets it", gained[b] == 2 and gained[a] == nil)
        gained = {}
        victim():damage(10, nil, nil, {})
        check("another enemy's kill gives nobody XP", next(gained) == nil)
        local hit = victim()
        hit.hpBar.currentHP = 100
        hit:damage(1, nil, nil, a)
        check("a player's hit is remembered", hit.lastHitBy == a)

        -- Structures: whoever finishes it
        gained = {}
        local toasts = 0
        local ui = {toast = function() toasts = toasts + 1 end}
        with({map = {structures = {camp = {guards = 2, killed = 0, cleared = false, level = 1},
                lair = {guards = 1, killed = 0, cleared = false, level = 1}}}, uihandler = ui}, function()
            Structures.guardDied({structureId = "camp"}, a)
            check("a guard short of the last clears nothing", next(gained) == nil and not map.structures.camp.cleared)
            Structures.guardDied({structureId = "camp"}, b)
            check("the one who kills the last guard gets the clear", gained[b] == STRUCTURE_XP and gained[a] == nil
                and map.structures.camp.cleared)
            check("only that player's screen says so", toasts == 0)
            gained = {}
            Structures.bossDefeated("lair", a, 0, 0)
            check("the one who beats the boss gets the lair", gained[a] == STRUCTURE_XP and gained[b] == nil)
            check("this computer's player sees its message", toasts == 1)
        end)
    end)
    if not ok then
        check("ran without an error", false, err)
    end
    Levels.gain = realGain
    local saved = plainCopy({lastHitBy = a, killedBy = b, statuses = {burn = {setBy = a, dps = 2}}})
    check("who hit it isnt saved", saved.lastHitBy == nil and saved.killedBy == nil and saved.statuses.burn.setBy == nil
        and saved.statuses.burn.dps == 2)
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.actors()
    section = "actors"
    -- Actions name the player doing them(multiplayer step 6), with stand-in players
    local Players = require "entities.players"
    local Drops = require "world_utils.drops"
    local Entity = require "entities.entity"
    local TorchBlock = require "blocks.torchBlock"
    local Items = require "items.items"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x)
        return {body = {getWorldCenter = function() return x, 0 end}, isDead = function() return false end,
            perk = function(self, name, none) return none end, inventory = Inventory(INVENTORY_SIZE)}
    end
    local item
    for name, def in pairs(ITEM_REGISTRY) do
        if type(def) == "table" and Items.maxStack(name) > 1 and item == nil then item = name end
    end
    local near = ITEM_PICKUP_DISTANCE * 0.5
    local a, b = at(100 - near), at(100 + near * 0.4)     -- Both close enough, b closer
    Players.reset()
    Players.add(a)
    Players.add(b)
    local function drop()
        return {item = item, count = 3, age = 10, pickupDelay = 0,
            body = {getPosition = function() return 100, 0 end, isActive = function() return true end, setActive = function() end,
                setLinearVelocity = function() end, setGravityScale = function() end, isDestroyed = function() return false end,
                destroy = function() end},
            fixture = {setSensor = function() end}}
    end
    with({map = {center = {x = 0, y = 0}, inHitboxWindow = function() return true end}}, function()
        local drops = Drops:new()
        drops.list = {drop()}
        drops:update(0)
        check("a drop goes to the player who reaches it first", Inventories.count(b.inventory, item) == 3
            and Inventories.count(a.inventory, item) == 0 and #drops.list == 0)
        check("another player's pickup isnt shown on this screen", #drops.pickups == 0)
        -- A full inventory leaves it for the other player
        for i = 1, #b.inventory.slots do b.inventory.slots[i] = {item = "Torch", count = Items.maxStack("Torch")} end
        drops.list = {drop()}
        drops:update(0)
        check("a player with no room leaves it to the other", Inventories.count(a.inventory, item) == 3)
        check("this computer's player sees its own pickup", #drops.pickups == 1)
    end)

    -- A torch taken off the wall goes to the player who took it
    local c = at(0)
    TorchBlock.interact({name = "Torch", destroy = function() end, x = 0, y = 0, width = 1, height = 1}, c)
    check("a torch goes back to the player taking it", Inventories.count(c.inventory, "Torch") == 1)

    -- An automaton's kill counts for its owner
    local victim = setmetatable({body = {getWorldCenter = function() return 0, 0 end}}, {__index = Entity})
    victim.lastHitBy = a
    check("an automaton's kill counts for its owner", victim:killer({alliedWithPlayer = true, owner = b}) == b)
    local saved = plainCopy({setBy = a, automaton = {owner = b, name = "Automaton"}})
    check("players arent saved with a block", saved.setBy == nil and saved.automaton.owner == nil and saved.automaton.name == "Automaton")
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.sides()
    section = "sides"
    -- Who a hit passes by(multiplayer step 7): players spare each other unless the world has friendly fire
    local Players = require "entities.players"
    local Form = require "forms.form"
    local ManaBlock = require "blocks.manaBlock"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function at(x)
        local p = {dead = false}
        p.body = {getWorldCenter = function() return x, 0 end}
        p.isDead = function() return p.dead end
        return p
    end
    local a, b = at(0), at(50)
    Players.reset()
    Players.add(a)
    Players.add(b)
    local enemy = {body = {getWorldCenter = function() return 10, 0 end}}
    local guard = {alliedWithPlayer = true}
    local function spellBy(caster) return setmetatable({player = caster}, {__index = Form}) end
    with({map = {settings = {}}}, function()
        check("friendly fire is off by default", not Players.friendlyFire())
        check("a player's spell passes the other player", spellBy(a):isCaster(b))
        check("a player's spell still hits enemies", not spellBy(a):isCaster(enemy))
        check("an enemy's spell hits every player", not spellBy(enemy):isCaster(a) and not spellBy(enemy):isCaster(b))
        check("an automaton's spell passes every player", spellBy(guard):isCaster(a) and spellBy(guard):isCaster(b))
    end)
    with({map = {settings = {friendlyFire = true}}}, function()
        check("friendly fire comes from the world settings", Players.friendlyFire())
        check("with friendly fire a player's spell hits the other player", not spellBy(a):isCaster(b))
        check("but never its own caster", spellBy(a):isCaster(a))
        check("an automaton still spares players", spellBy(guard):isCaster(b))
    end)

    -- A player's mana block casts as the player who made it
    local block = setmetatable({byPlayer = true, casterPlayer = b}, {__index = ManaBlock})
    check("a mana block casts as its player", block:castBy() == b)
    b.dead = true
    check("not while that player is dead", block:castBy() == nil)
    b.dead = false
    block.casterPlayer = nil
    check("a loaded block casts as the first player", block:castBy() == a)
    local saved = plainCopy({casterPlayer = a, byPlayer = true})
    check("the block's player isnt saved", saved.casterPlayer == nil and saved.byPlayer == true)
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.networks()
    section = "networks"
    -- Mana networks have an owner(multiplayer step 8): only the owner fills, uses and connects to their network
    local Players = require "entities.players"
    local ManaNetwork = require "world_utils.manaNetwork"
    local Block = require "blocks.block"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    local function playerAt(name, x, regen)
        local p = {name = name, manaBar = {currentMana = 20, maxMana = 20, manaRegen = regen}}
        p.body = {getWorldCenter = function() return x, 0 end}
        p.isDead = function() return false end
        p.perk = function(self, name, none) return none end
        return p
    end
    local cells = {}
    local function node(mx, owner, battery)
        -- A one tile node, a battery when battery is true
        local n = {mx = mx, my = 0, networkOwner = owner, mana = battery and 0 or nil}
        n.box = function() return mx * TILE_SIZE, 0, TILE_SIZE, TILE_SIZE end
        n.beamPoint = function() return mx * TILE_SIZE, 0 end
        cells[mx] = n
        return n
    end
    local mine = node(0, "a", true)
    local conduit = node(2, "a")
    local theirs = node(1000, "b", true)
    local nobodys = node(3000, nil, true)
    conduit.networkController, nobodys.networkController = true, true
    local nodes = {}
    for mx, n in pairs(cells) do
        nodes[n] = true
    end
    local stub = {manaNodes = nodes, nodesVersion = 1, seed = 1,
        get = function(self, mx, my) return cells[mx] end,
        mapToTile = function(self, mx, my) return mx, my + 100000 end}
    local a, b = playerAt("a", TILE_SIZE, 3), playerAt("b", TILE_SIZE * 2, 100)
    Players.reset()
    Players.add(a)
    Players.add(b)
    with({map = stub}, function()
        ManaNetwork.update(1)
        local ley = ManaNetwork.leyRate(mine)
        check("a network's owner is the owner of its nodes", ManaNetwork.ownerOf(conduit) == "a")
        check("a network nobody owns has no owner", ManaNetwork.ownerOf(nobodys) == nil)
        check("the owner fills their batteries", math.abs(mine.mana - (3 + ley)) < 0.001)
        check("another full player next to it doesnt", mine.mana < 50)
        check("the owner is joined to their network", ManaNetwork.inReach(a)[1] == mine)
        check("the other player isnt", #ManaNetwork.inReach(b) == 0)
        check("the local player's network by default", ManaNetwork.inReach()[1] == mine)

        mine.mana, mine.feedPlayer = 50, true
        check("a feeding battery adds to its owner's mana", ManaNetwork.available(a) == 70)
        check("but not to another player's", ManaNetwork.available(b) == 20)
        ManaNetwork.pay(a, 30)
        check("the owner's cast is paid by the battery first", mine.mana == 20 and a.manaBar.currentMana == 20)
        ManaNetwork.pay(b, 5)
        check("another player pays with their own mana", mine.mana == 20 and b.manaBar.currentMana == 15)

        check("a player may use their own network", ManaNetwork.ownedBy(mine, a))
        check("not another player's", not ManaNetwork.ownedBy(mine, b))
        check("anyone may use a network nobody owns", ManaNetwork.ownedBy(nobodys, a) and ManaNetwork.ownedBy(nobodys, b))
        local x, y = 4 * TILE_SIZE, 0
        check("placing near another player's network is refused", ManaNetwork.othersNear(b, x, y, TILE_SIZE, TILE_SIZE))
        check("the owner may place there", not ManaNetwork.othersNear(a, x, y, TILE_SIZE, TILE_SIZE))
        check("near a network nobody owns anyone may",
            not ManaNetwork.othersNear(b, 3002 * TILE_SIZE, 0, TILE_SIZE, TILE_SIZE))
        check("far from every network anyone may", not ManaNetwork.othersNear(b, 500 * TILE_SIZE, 0, TILE_SIZE, TILE_SIZE))

        -- Without its owner's Mana Controller a network keeps its mana and does nothing
        check("a network with its controller works", ManaNetwork.isOn(mine) and ManaNetwork.offHint(mine) == "")
        check("another one doesnt", not ManaNetwork.isOn(theirs) and ManaNetwork.offHint(theirs):find("Mana Controller") ~= nil)
        conduit.networkController = false
        stub.nodesVersion = 2
        ManaNetwork.update(1)
        local kept = mine.mana
        ManaNetwork.update(1)
        check("off without it, with its mana kept", not ManaNetwork.isOn(mine) and kept > 0 and mine.mana == kept)
        check("nobody gets any", ManaNetwork.stored(mine) == 0 and ManaNetwork.take(mine, 5) == 0 and #ManaNetwork.inReach(a) == 0)
        local near, off = ManaNetwork.nodeNear(TILE_SIZE, 0)
        check("whoever looks for one knows", near == nil and off == true)
        -- A joined computer that doesnt see the controller goes by the host's word
        mine.networkOn = true
        ManaNetwork.follow(0)
        check("a joined computer believes the host", ManaNetwork.isOn(conduit) and ManaNetwork.inReach(a)[1] == mine)
        conduit.networkController = true
        stub.nodesVersion = 3
        ManaNetwork.update(0)
        check("on again with it", ManaNetwork.isOn(mine) and conduit.networkOn)

        -- A player standing at a network nobody owns uses it
        b.body.getWorldCenter = function() return 3000 * TILE_SIZE, 0 end
        ManaNetwork.update(0)
        check("a player joins a network nobody owns", ManaNetwork.inReach(b)[1] == nobodys)
    end)

    -- The owner is saved on the block
    local block = setmetatable({hpBar = {currentHP = 5, maxHP = 5}, width = TILE_SIZE, height = TILE_SIZE,
        networkOwner = "a"}, {__index = Block})
    check("a block with an owner saves its own state", block:hasOwnState())
    check("the owner is saved", plainCopy(block).networkOwner == "a")
    local loaded = setmetatable({}, {__index = Block})
    loaded:load({hpBar = block.hpBar, networkOwner = "a"})
    check("the owner is loaded", loaded.networkOwner == "a")
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.commands()
    section = "commands"
    -- A player acts on its command, not on the keyboard and mouse(multiplayer step 9)
    local PlayerCasting = require "magic.playerCasting"
    local PlayerInput = require "entities.playerInput"
    local function near(x, y, ex, ey) return math.abs(x - ex) < 0.001 and math.abs(y - ey) < 0.001 end
    local caster = {direction = "right", body = {getWorldCenter = function() return 0, 0 end, getGravityScale = function() return 1 end}}
    caster.command = {aimX = 0, aimY = 50}
    check("mouse aim goes to the command's aim point", near(0, 1, PlayerCasting.aim(caster, "mouse")))
    caster.command = {left = true, aimUp = true}
    local r = math.sqrt(0.5)
    check("key aim comes from the command's keys", near(-r, -r, PlayerCasting.aim(caster, "keys")))
    caster.command = {}
    check("with nothing aimed at it faces its way", near(1, 0, PlayerCasting.aim(caster, "mouse")))
    caster.direction = "left"
    check("and with no keys held too", near(-1, 0, PlayerCasting.aim(caster, "keys")))

    -- Applying: no command means no moving and nothing cast, a dead player keeps its command but cant cast
    local who = {dead = false, updates = 0, body = caster.body, direction = "right"}
    who.update = function(self) self.updates = self.updates + 1 end
    who.isDead = function(self) return self.dead end
    PlayerInput.apply(who, nil, 0.1)
    check("no command: it doesnt move", who.updates == 0)
    check("no command: it holds nothing", who.command == PlayerInput.EMPTY)
    who.dead = true
    local command = {right = true, keys = {}}
    PlayerInput.apply(who, command, 0.1)
    check("a command moves it(a dead one counts its respawn)", who.updates == 1)
    check("it keeps the command it acted on", who.command == command)
    check("a dead player places nothing", who.placeTimer == nil)
    local saved = plainCopy({command = command, remoteCommand = command, placeTimer = 1, name = "a"})
    check("commands arent saved", saved.command == nil and saved.remoteCommand == nil and saved.placeTimer == nil
        and saved.name == "a")
end


function Tests.smoothing()
    section = "smoothing"
    -- Drawing blends moving bodies between their last two steps, then puts them back(multiplayer step 10)
    local Smoothing = require "world_utils.smoothing"
    local Players = require "entities.players"
    local keptAll, keptLocal = Players.all, Players.localPlayer
    Players.reset()
    local function body(kind, x, y)
        local b = {kind = kind, x = x, y = y, awake = true, destroyed = false}
        function b:getType() return self.kind end
        function b:isAwake() return self.awake end
        function b:isDestroyed() return self.destroyed end
        function b:getPosition() return self.x, self.y end
        function b:getWorldCenter() return self.x, self.y end
        function b:setPosition(x, y) self.x, self.y = x, y end
        return b
    end
    local moving, still, wall = body("dynamic", 0, 0), body("dynamic", 5, 5), body("static", 9, 9)
    with({p_world = {getBodies = function() return {moving, still, wall} end}, map = {enemies = {enemies = {}}}}, function()
        Smoothing.remember()
        moving.x, moving.y = 10, 20       -- The step moves one body
        Smoothing.apply(0.25)
        check("a moved body is drawn part of the way", moving.x == 2.5 and moving.y == 5)
        check("a body that didnt move stays", still.x == 5 and still.y == 5)
        check("static bodies are left alone", wall.x == 9)
        Smoothing.restore()
        check("after drawing it is back where the game has it", moving.x == 10 and moving.y == 20)
        Smoothing.apply(0.5)
        Smoothing.apply(1)
        check("blending twice blends from the real place", moving.x == 10 and moving.y == 20)
        Smoothing.restore()
        Smoothing.remember()
        moving.x = 30
        Smoothing.apply(0.5)
        moving.destroyed = true
        Smoothing.restore()
        check("a body destroyed while drawn is skipped", moving.x == 20)
        moving.destroyed = false
        Smoothing.remember()
        check("a new step remembers from the real places", moving.x == 20)
        Smoothing.restore()
        Smoothing.remember()
        moving.x = 40
        Smoothing.apply(0.5)
        -- A new world releases every old body: touching one would be an error
        function moving:isDestroyed() error("released") end
        function moving:setPosition() error("released") end
        p_world = {getBodies = function() return {} end}
        Smoothing.restore()
        Smoothing.apply(0.5)
        check("a new physics world forgets the old bodies", true)
    end)
    Players.all, Players.localPlayer = keptAll, keptLocal
end


function Tests.multiplayerMenu()
    section = "multiplayer menu"
    -- The multiplayer screen's form: what it lets through and what it asks for(not connected to a network yet)
    local MultiplayerMenu = require "ui.multiplayerMenu"
    local worlds = {"World 1", "World 2"}
    local host = {name = "Ada", mode = "host", world = "World 2", hostPort = "22122", maxPlayers = 3}
    local join = {name = "Bo", mode = "join", address = "192.168.1.5", joinPort = "22122"}
    check("a filled host form is fine", MultiplayerMenu.problem(host, worlds) == nil)
    check("a filled join form is fine", MultiplayerMenu.problem(join, worlds) == nil)
    local function with(f, key, value)
        local copy = {}
        for k, v in pairs(f) do copy[k] = v end
        copy[key] = value
        return MultiplayerMenu.problem(copy, worlds)
    end
    check("a name is needed", with(host, "name", "  ") ~= nil)
    check("a name isnt too long", with(host, "name", string.rep("a", 17)) ~= nil)
    check("a name is safe for a folder", with(host, "name", "a/b") ~= nil)
    check("a host picks one of their worlds", with(host, "world", "Nowhere") ~= nil)
    check("a port is a number", with(host, "hostPort", "abc") ~= nil)
    check("a port is in range", with(join, "joinPort", "80") ~= nil and with(join, "joinPort", "70000") ~= nil)
    check("a whole port", with(join, "joinPort", "2212.5") ~= nil)
    check("an address is needed", with(join, "address", "") ~= nil)
    check("an address has no spaces", with(join, "address", "a b") ~= nil)
    local r = MultiplayerMenu.requestOf(host)
    check("hosting asks for the world, port and players", r.mode == "host" and r.world == "World 2" and r.port == 22122
        and r.maxPlayers == 3 and r.name == "Ada")
    check("the port is only opened when asked", r.forward == false and MultiplayerMenu.requestOf({mode = "host", forward = true}).forward)
    r = MultiplayerMenu.requestOf(join)
    check("joining asks for the address and port", r.mode == "join" and r.address == "192.168.1.5" and r.port == 22122)
end


function Tests.network()
    section = "network"
    -- Joining a host(see network/net.lua): who is turned away, then a real join over localhost
    local Net = require "network.net"
    local enet = require "enet"
    local binser = require "libraries.binser.binser"
    local ok = {name = "Bo", version = GAME_VERSION, mods = {}}
    for i, mod in ipairs(MODS) do
        table.insert(ok.mods, mod.name)
    end
    local function with(key, value)
        local hello = {}
        for k, v in pairs(ok) do hello[k] = v end
        hello[key] = value
        return hello
    end
    check("a matching player can join", Net.refusal(ok, {"Ada"}, 1, 4) == nil)
    check("another version is turned away", Net.refusal(with("version", "old"), {"Ada"}, 1, 4) ~= nil)
    check("other mods are turned away", Net.refusal(with("mods", {"SomeMod"}), {"Ada"}, 1, 4) ~= nil)
    check("a full world turns away", Net.refusal(ok, {"Ada", "Cy"}, 2, 2) ~= nil)
    check("a name already playing is turned away", Net.refusal(with("name", "ada"), {"Ada"}, 1, 4) ~= nil)
    check("a name unsafe for a folder is turned away", Net.refusal(with("name", "a/b"), {"Ada"}, 1, 4) ~= nil)
    check("garbage is turned away", Net.refusal(nil, {"Ada"}, 1, 4) ~= nil)
    local PlayerSync = require "network.playerSync"
    local moving = PlayerSync.movementOnly({left = true, cast = true, place = true, keys = {q = true}, aimX = 5})
    check("other players only move on a joined computer", moving.left and not moving.cast and not moving.place
        and next(moving.keys) == nil and moving.aimX == 5)
    local cleaned = PlayerSync.clean({left = "yes", cast = true, aimX = "far", keys = {q = true, [3] = true}})
    check("a command from the network is cleaned", cleaned.left == false and cleaned.cast == true
        and cleaned.aimX == nil and cleaned.keys.q == true and cleaned.keys[3] == nil)
    check("a broken command is nothing", PlayerSync.clean("junk").cast ~= true)
    check("a near position is believed", PlayerSync.trusted(0, 0, TILE_SIZE * 2, 0))
    check("a far position isnt", not PlayerSync.trusted(0, 0, TILE_SIZE * (TRUSTED_MOVE + 1), 0))

    -- A block as the network sends it, the way a save keeps it(see Map.blockEntry)
    local Map = require "world_utils.map"
    initVars()
    local fresh = map:newBlock("Stone", 7, 3)
    local entry = Map.blockEntry(fresh)
    check("a fresh block is sent by name", entry.name == "Stone" and entry.data == nil)
    check("air is sent as nothing", Map.blockEntry(nil) == nil)
    map:set(7, 3, fresh)
    fresh.hpBar.currentHP = fresh.hpBar.maxHP - 1
    entry = Map.blockEntry(fresh)
    local rebuilt = map:blockOfEntry(entry, 7, 3)
    check("a damaged block keeps its damage", entry.data ~= nil and rebuilt ~= nil and rebuilt.name == "Stone"
        and rebuilt.hpBar.currentHP == fresh.hpBar.maxHP - 1)
    check("an unknown block is air", map:blockOfEntry({name = "NoSuchBlock"}, 7, 3) == nil)

    -- A joined computer's copies(see network/entitySync): made, moved, shown, then gone when the host stops saying
    local EntitySync = require "network.entitySync"
    local savedState = game_state
    game_state = IN_WORLD_STATE
    EntitySync.reset()
    map.drops:clear()
    map.drops.remote = true
    local before = #map.enemies.enemies
    EntitySync.apply({n = 1, enemies = {{id = 7, name = "Zombie", x = 100, y = -400, vx = 30, vy = 0,
        state = {facing = "left", hp = 5, maxHp = 40, level = 3, swipe = -1, flash = true}}},
        drops = {{id = 9, item = "Dirt", count = 4, x = 50, y = -400, vx = 0, vy = 0}}})
    local copy = map.enemies.enemies[#map.enemies.enemies]
    local cx = copy.body:getPosition()
    check("a copy of the host's enemy is made", #map.enemies.enemies == before + 1 and copy.remote and copy.netId == 7
        and cx == 100)
    check("a copy's touch hurts no one here", (copy.contactDamage or 0) == 0)
    check("the copy looks like the host's", copy.hpBar.currentHP == 5 and copy.hpBar.maxHP == 40 and copy.level == 3
        and copy.facing == "left" and copy.swipe ~= nil and copy.flashTime > 0)
    local enemyCopies, dropCopyCount = EntitySync.copies()
    check("a copy of the host's drop is made", dropCopyCount == 1 and #map.drops.list == 1
        and map.drops.list[1].count == 4)
    EntitySync.clientStep(1 / 60)
    local localPlayer = require("entities.players").localPlayer
    local lx, ly = localPlayer.body:getPosition()
    map.drops.list[1].body:setPosition(lx, ly)
    map.drops.list[1].age = 100
    map.drops:update(1 / 60)
    check("a copy of a drop isnt picked up here", #map.drops.list == 1)
    EntitySync.apply({n = 1, enemies = {}, drops = {}})
    check("an older snapshot is ignored", #map.enemies.enemies == before + 1)
    EntitySync.apply({n = 2, enemies = {}, drops = {}})
    check("copies the host stops sending are gone", #map.enemies.enemies == before and #map.drops.list == 0)
    EntitySync.reset()
    map.drops.remote = false
    game_state = savedState

    -- A real host and a plain enet client on this computer, in a throwaway world
    local Players = require "entities.players"
    local savedWorld = currentWorld
    initVars()
    currentWorld = "_networkTest"
    local hosted = Net.host({name = "Ada", port = 22197, maxPlayers = 2})
    check("the host listens", hosted and Net.role == "host")
    if not hosted then
        return
    end
    local client = enet.host_create(nil, 1, 2)
    local peer = client:connect("localhost:22197", 2)
    local got = {}
    local deadline = love.timer.getTime() + 3
    while love.timer.getTime() < deadline and got.roster == nil do
        Net.update()
        local event = client:service(10)
        if event ~= nil and event.type == "connect" then
            peer:send(binser.serialize({type = "hello", name = "Bo", version = GAME_VERSION, mods = ok.mods}), 0, "reliable")
        elseif event ~= nil and event.type == "receive" then
            local message = binser.deserialize(event.data)[1]
            got[message.type] = message
        end
    end
    check("the joiner is welcomed", got.welcome ~= nil and got.welcome.host == "Ada")
    check("the joiner hears who is connected", got.roster ~= nil and got.roster.names[1] == "Ada" and got.roster.names[2] == "Bo")
    check("the host knows the joiner", #Net.roster == 2 and Net.roster[2] == "Bo")
    check("the joiner's player is in the host's world", #Players.all == 2 and Players.all[2].name == "Bo"
        and Players.localPlayer ~= Players.all[2])
    local function unpacked(text)
        local ok, results = pcall(function()
            return binser.deserialize(love.data.decompress("string", "zlib", text))
        end)
        return ok and results[1] or nil
    end
    local world = got.welcome and unpacked(got.welcome.world)
    local files = got.welcome and unpacked(got.welcome.player)
    check("the welcome holds the world", type(world) == "table" and world.seed == map.seed)
    check("the welcome holds their player", type(files) == "table" and files[PLAYER_FILENAME] ~= nil)

    -- Moving together(see network/playerSync): the joiner's command and position reach the host, the host's snapshot
    -- says where everyone is
    local PlayerSync = require "network.playerSync"
    local bo = Players.all[2]
    local bx, by = bo.body:getPosition()
    local function sendRaw(message)
        peer:send(binser.serialize(message), 1, "unsequenced")
    end
    sendRaw({type = "move", n = 5, c = {right = true, cast = true, keys = {q = true}}, x = bx + 20, y = by, vx = 100, vy = 0})
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and bo.remoteCommand == nil do
        Net.update()
        client:service(10)
    end
    local hx = bo.body:getPosition()
    check("the host acts on the joiner's command", bo.remoteCommand ~= nil and bo.remoteCommand.right == true
        and bo.remoteCommand.cast == true and bo.remoteCommand.keys.q == true)
    check("the host takes a near position", math.abs(hx - (bx + 20)) < 0.01)
    sendRaw({type = "move", n = 4, c = {left = true}, x = bx, y = by, vx = 0, vy = 0})
    sendRaw({type = "move", n = 6, c = {}, x = bx + 100 * TILE_SIZE, y = by, vx = 0, vy = 0})
    deadline = love.timer.getTime() + 1
    while love.timer.getTime() < deadline do
        Net.update()
        client:service(5)
    end
    hx = bo.body:getPosition()
    check("an older move is ignored", bo.remoteCommand.left ~= true)
    check("a position across the world isnt believed", math.abs(hx - (bx + 20)) < 0.01)
    PlayerSync.hostStep(1)
    local snapshot = nil
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and snapshot == nil do
        Net.update()
        local event = client:service(10)
        if event ~= nil and event.type == "receive" then
            local message = binser.deserialize(event.data)[1]
            snapshot = message.type == "players" and message or nil
        end
    end
    check("the host sends where every player is", snapshot ~= nil and #snapshot.list == 2
        and snapshot.list[2].name == "Bo" and snapshot.list[2].c.cast == nil)

    -- Blocks(see network/blockSync): a cell changed twice in a step is sent once, as it is at the end of the step
    local BlockSync = require "network.blockSync"
    local Map = require "world_utils.map"
    map:set(4, 3, map:newBlock("Dirt", 4, 3))
    map:set(4, 3, map:newBlock("Stone", 4, 3))
    map:set(5, 3, map:newBlock("Stone", 5, 3))
    map:set(5, 3, nil)
    check("changed cells wait for the end of the step", BlockSync.pending() == 2)
    BlockSync.hostStep()
    check("the step sends them", BlockSync.pending() == 0)
    local blocks = nil
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and blocks == nil do
        Net.update()
        local event = client:service(10)
        if event ~= nil and event.type == "receive" then
            local message = binser.deserialize(event.data)[1]
            blocks = message.type == "blocks" and message or nil
        end
    end
    local byCell = {}
    for i, cell in ipairs(blocks and blocks.list or {}) do
        byCell[cell.x .. "," .. cell.y] = cell
    end
    check("a placed block is sent as it ended", byCell["4,3"] ~= nil and byCell["4,3"].block.name == "Stone")
    check("a removed block is sent as air", byCell["5,3"] ~= nil and byCell["5,3"].block == nil)

    -- Enemies and drops(see network/entitySync): the ones near the joiner, numbered
    local EntitySync = require "network.entitySync"
    local bx2, by2 = bo.body:getWorldCenter()
    local nearZombie = ENTITY_REGISTRY["Zombie"]:new(bx2 + 3 * TILE_SIZE, by2 - TILE_SIZE)
    local farZombie = ENTITY_REGISTRY["Zombie"]:new(bx2 + (NET_VIEW_DISTANCE + 10) * TILE_SIZE, by2 - TILE_SIZE)
    map.enemies:addEnemy(nearZombie)
    map.enemies:addEnemy(farZombie)
    local drop = map.drops:make({item = "Dirt", count = 3, x = bx2 - 2 * TILE_SIZE, y = by2})
    local view = EntitySync.snapshotFor(bo)
    local zombies = 0
    for i, entry in ipairs(view.enemies) do
        zombies = zombies + ((entry.name == "Zombie") and 1 or 0)
    end
    check("an enemy near the joiner is sent, a far one isnt", zombies == 1 and nearZombie.netId ~= nil
        and farZombie.netId == nil)
    check("a drop near the joiner is sent", #view.drops == 1 and view.drops[1].item == "Dirt"
        and view.drops[1].count == 3 and drop.netId ~= nil)
    EntitySync.hostStep(1)
    local things = nil
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and things == nil do
        Net.update()
        local event = client:service(10)
        if event ~= nil and event.type == "receive" then
            local message = binser.deserialize(event.data)[1]
            things = message.type == "things" and message or nil
        end
    end
    check("the joiner is told about them", things ~= nil and #things.enemies >= 1 and #things.drops == 1)
    map.enemies:removeEnemy(nearZombie)
    map.enemies:removeEnemy(farZombie)
    nearZombie:destroy()
    farZombie:destroy()
    map.drops:removeDrop(drop)
    peer:disconnect_now()
    client:destroy()
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and #Net.roster > 1 do
        Net.update()
        love.timer.sleep(0.01)
    end
    check("the host sees them leave", #Net.roster == 1)
    check("their player leaves the world", #Players.all == 1)
    check("their player is saved in their folder",
        love.filesystem.getInfo(SAVE_FOLDER .. "/_networkTest/" .. PLAYERS_FOLDER .. "/Bo/" .. PLAYER_FILENAME) ~= nil)
    Net.stop()
    check("stopping goes offline", Net.role == "offline")

    -- A host that stops says goodbye to whoever is in(see "bye" in network/net)
    local stopOk = Net.host({name = "Ada", port = 22197, maxPlayers = 2})
    local again = enet.host_create(nil, 1, 2)
    local againPeer = again:connect("localhost:22197", 2)
    local heard = {}
    deadline = love.timer.getTime() + 3
    while love.timer.getTime() < deadline and heard.welcome == nil do
        Net.update()
        local event = again:service(10)
        if event ~= nil and event.type == "connect" then
            againPeer:send(binser.serialize({type = "hello", name = "Cy", version = GAME_VERSION, mods = ok.mods}), 0, "reliable")
        elseif event ~= nil and event.type == "receive" then
            heard[binser.deserialize(event.data)[1].type] = true
        end
    end
    local stopped, stopErr = pcall(Net.stop)
    check("a host with a player in stops cleanly", stopOk and stopped, tostring(stopErr))
    deadline = love.timer.getTime() + 2
    while love.timer.getTime() < deadline and not heard.disconnect1 do
        local event = again:service(10)
        if event ~= nil and event.type == "receive" then
            heard[binser.deserialize(event.data)[1].type] = true
        elseif event ~= nil then
            heard[event.type .. tostring(event.data)] = true
        end
    end
    local names = {}
    for k in pairs(heard) do table.insert(names, k) end
    check("its players hear it stopped on purpose", heard.disconnect1 == true, table.concat(names, ","))
    again:destroy()
    deleteWorld("_networkTest")
    currentWorld = savedWorld
    initVars()
end


function Tests.saves()
    section = "saves"
    -- Each player has their own folder in a world(multiplayer step 11)
    -- A real world is made, saved, loaded and deleted, so this runs last
    local world = "__test_saves__"
    deleteWorld(world)
    if p_world ~= nil and not p_world:isDestroyed() then
        p_world:destroy()
    end
    initVars()
    local Players = require "entities.players"
    local player = Players.localPlayer
    player.xp = 123
    player.inventory.slots[1] = {item = "Stone", count = 7}
    saveScene(world)
    local root = SAVE_FOLDER .. "/" .. world
    local folder = playerFolder(world, player)
    check("the player is saved in their own folder", love.filesystem.getInfo(folder .. "/" .. PLAYER_FILENAME) ~= nil
        and love.filesystem.getInfo(folder .. "/" .. INVENTORY_FILENAME) ~= nil)
    check("not at the world folder", love.filesystem.getInfo(root .. "/" .. PLAYER_FILENAME) == nil)
    check("the world's own files stay at its folder", hasSave(world)
        and love.filesystem.getInfo(root .. "/" .. ENTITIES_FILENAME) ~= nil)

    loadScene(world)
    player = Players.localPlayer
    check("loading gives the player back", player.xp == 123)
    check("with their bag", player.inventory.slots[1] and player.inventory.slots[1].item == "Stone"
        and player.inventory.slots[1].count == 7)

    -- A player whose name isnt a safe folder name
    check("a name is made safe for a folder", playerFolder("w", {name = "a/b:c"}) == SAVE_FOLDER .. "/w/" .. PLAYERS_FOLDER .. "/a_b_c")
    check("an empty name gets a folder too", playerFolder("w", {name = ""}):match("/player$") ~= nil)
    deleteWorld(world)
    check("the test world is gone", love.filesystem.getInfo(root) == nil)
end


function Tests.spellGhosts()
    section = "spellGhosts"
    -- Every form as a ghost on a joined computer(see network/spellSync): drawn and run from what the host sent,
    -- and nothing in the world changes
    local SpellSync = require "network.spellSync"
    local Players = require "entities.players"
    initVars()
    local caster = Players.localPlayer
    local cx, cy = caster.body:getWorldCenter()
    local made, forms = 0, 0
    for name, rune in pairs(RUNE_REGISTRY) do
        if rune.kind == "form" and rune.form ~= nil then
            forms = forms + 1
            local spell = Spell.fromData({core = name, slots = {}})
            spell.cooldownEnd = nil
            caster.manaBar.currentMana = 1000
            spell:shoot(caster, cx, cy - TILE_SIZE * 2, 1, 0)
        end
    end
    spells:castQueued()
    local snapshot = SpellSync.snapshotFor(caster)
    -- Only the ghosts are left, as on a joined computer
    for i = #spells.spells, 1, -1 do
        spells:destroy(spells.spells[i].instance)
    end
    spells.scheduled, spells.queue = {}, {}
    local blocks = 0
    for key in pairs(map.chunks) do blocks = blocks + 1 end
    local enemies = #map.enemies.enemies
    local ghosts = {}
    for i, entry in ipairs(snapshot) do
        local ghost = SpellSync.makeGhost(entry.form, entry.state)
        if ghost ~= nil then
            made = made + 1
            ghosts[i] = ghost
        end
    end
    check("every cast form is sent", #snapshot >= 1 and made == #snapshot, made .. " of " .. #snapshot)
    local saved = spells.ghosts
    spells.ghosts = ghosts
    local ok, err = pcall(function()
        for step = 1, 30 do
            spells:update(1 / 60)
        end
        love.graphics.push("all")
        spells:draw()
        love.graphics.pop()
    end)
    check("ghosts run and draw", ok, tostring(err))
    local after = 0
    for key in pairs(map.chunks) do after = after + 1 end
    check("ghosts change nothing in the world", after == blocks and #map.enemies.enemies == enemies
        and #spells.spells == 0, after .. "/" .. blocks .. " " .. #spells.spells)
    spells.ghosts = saved
    check("an unknown form makes no ghost", SpellSync.makeGhost("NoSuchForm", {x = 0, y = 0}) == nil)
    check("a ghost needs a place", SpellSync.makeGhost("Bullet", {}) == nil)

    -- A cast circle and a popup reach a joined computer
    SpellSync.reset()
    local before = #spells.circles
    SpellSync.applyCasts({casts = {{id = 4, version = 1, x = 10, y = 20, dirX = 1, dirY = 0,
        data = require("libraries.binser.binser").serialize(Spell.fromData({core = "Bullet", slots = {}}):toData())}},
        popups = {{text = "Blocked", x = 0, y = 0}}})
    check("a cast shows its circle", #spells.circles == before + 1)
    SpellSync.applyCasts({casts = {{id = 4, version = 1, x = 10, y = 20, dirX = 1, dirY = 0}}})
    check("a known spell comes without its data", #spells.circles == before + 1)
    SpellSync.reset()
end


function Tests.spellLook()
    section = "spellLook"
    -- What spells look like(see magic/spellLook): runes add up to a shape, every form draws with every element, and
    -- hits show on joined computers
    local SpellLook = require "magic.spellLook"
    local SpellSync = require "network.spellSync"
    local Players = require "entities.players"
    initVars()
    local function look(core, slots)
        for i = #slots + 1, SPELL_SLOTS do slots[i] = false end
        return Spell:new(core, slots):getParams().look
    end
    local plain = look("Bullet", {})
    check("a plain spell has no shape of its own", plain == nil)
    local two = look("Bullet", {"Damage", "Damage", "Pierce"})
    check("the same runes add up", two[2] == 2 and two[3] == 1 and two[1] == 0)
    local slow = look("Bullet", {"Speed", "Decelerate"})
    check("opposite runes cancel out", slow[1] == 0)
    for name, rune in pairs(RUNE_REGISTRY) do
        for trait in pairs(rune.look or {}) do
            local known = false
            for i, each in ipairs(SpellLook.TRAITS) do known = known or each == trait end
            check(name .. " has a known trait", known, trait)
        end
    end

    -- Every form with every element, and one no shader knows(a mod's)
    local caster = Players.localPlayer
    local cx, cy = caster.body:getWorldCenter()
    for i, element in ipairs({false, "Fire", "Frost", "Poison", "Lightning"}) do
        for core, rune in pairs(RUNE_REGISTRY) do
            if rune.kind == "form" then
                caster.manaBar.currentMana = 1000
                Spell:new(core, {element, "Speed", "Damage", "Rebound", false, false}):shoot(caster, cx, cy - TILE_SIZE * 3, 1, 0)
            end
        end
    end
    local ok, err = pcall(function()
        for step = 1, 5 do spells:update(1 / 60) spells:draw() end
        local odd = {elements = {"Shadow"}, color = {1, 0, 1}}
        SpellLook.orb(odd, 0, 0, 1, 0, 10)
        SpellLook.beam(odd, {0, 0, 50, 0}, 4, 1)
        SpellLook.impact(odd.elements, odd.color, 0, 0, 20)
        SpellLook.drawImpacts()
    end)
    check("every form draws with every element", ok, tostring(err))
    local state = nil
    for i, entry in ipairs(SpellSync.snapshotFor(caster)) do
        if entry.form == "Bullet" and entry.state.elements ~= nil then state = entry.state end
    end
    check("a joined computer is sent the shape", state ~= nil and state.look ~= nil and state.look[1] == 1 and state.lookSeed ~= nil)

    -- Boss attacks: their own bodies, also on a joined computer, and every tell draws
    local golem = ENTITY_REGISTRY.MagmaGolem:new(cx, cy)
    golem.wave.cooldownEnd = nil
    golem:fire(golem.wave, cx, cy - TILE_SIZE * 3, 1, 0)
    local waved = false
    for i, entry in ipairs(SpellSync.snapshotFor(caster)) do waved = waved or entry.state.lookKind == "wave" end
    check("a joined computer is sent a boss's look", waved)
    golem.falling = {{x = 0, left = 0.5}}
    golem.vents = {{0, 0}, {TILE_SIZE, 0}, {TILE_SIZE * 2, 0}, {TILE_SIZE * 9, 0}}
    local storm, unicorn = ENTITY_REGISTRY.StormElemental:new(cx, cy), ENTITY_REGISTRY.Unicorn:new(cx, cy)
    local lord = ENTITY_REGISTRY.KnightLord:new(cx, cy)
    lord:updateAnimation(0, false)
    lord.bolt:shoot(lord, cx, cy - TILE_SIZE * 3, 1, 0)
    local cut = nil
    for i, entry in ipairs(SpellSync.snapshotFor(caster)) do cut = entry.state.lookKind == "crescent" and entry.state or cut end
    check("the Knight Lord's cut has his light on a joined computer", cut ~= nil and cut.color[1] == LORD_LIGHT[1] and cut.color[2] == LORD_LIGHT[2])
    lord:startCast(lord.bolt, "bolt")
    lord.casting.clock = lord.casting.timeline.total * 0.6
    local copied = ENTITY_REGISTRY.KnightLord:new(cx, cy)
    copied:applyNetState(lord:netState())
    copied:remoteUpdate(0)
    local lit = pcall(function() copied:drawTells() copied:light(function() end) end)
    check("a copy of him gathers the same light", lit and math.abs(copied:charge() - lord:charge()) < 0.02 and lord:charge() > 0.5)
    copied:destroy()
    lord.casting, lord.state = nil, "daze"
    local dark = lord:charge()
    lord.state, lord.clock = "raise", 0.1
    check("his sword is dark while he is dazed, bright before a cleave", dark == 0 and lord:charge() > 0.8)
    storm.marks, storm.trail, storm.aimX, storm.aimY = {{x = 0, y = 0}}, {{x = 0, y = 0, time = 1}}, 1, 0
    local drawn, why = pcall(function()
        for i, set in ipairs({{golem, "erupt", "erupting", "throw", "cracked", "inhale", "breath", "pound", "quake"}, {storm, "strikes", "aim", "dash"}, {unicorn, "scrape", "charge"},
            {lord, "rest", "raise", "swing", "follow", "daze", "ready", "rush", "bolt", "wall", "call"}}) do
            for k = 2, #set do
                set[1].state, set[1].clock = set[k], 0.3
                set[1]:draw() set[1]:drawTells()
            end
        end
        spells:draw()
    end)
    check("boss tells draw", drawn, tostring(why))
    check("drawing leaves the shader and blend as they were", love.graphics.getShader() == nil and love.graphics.getBlendMode() == "alpha")
    golem:destroy() storm:destroy() unicorn:destroy() lord:destroy()

    -- One spell's update removing several others
    local list = spells.spells
    spells.spells = {}
    for i = 1, 4 do
        spells.spells[i] = {instance = {update = function() if i == 4 then spells.spells = {spells.spells[1]} end end}}
    end
    check("an update can remove several spells", pcall(spells.update, spells, 1 / 60))
    spells.spells = list

    -- The strip of a beam: one piece while straight, more where it turns
    local straight, long = SpellLook.beamStrip({0, 0, 10, 0, 20, 0, 30, 0}, 5)
    check("a straight beam is one piece", #straight == 4 and long == 30, #straight)
    local bounced = SpellLook.beamStrip({0, 0, 10, 0, 10, 10}, 5)
    check("a bounce starts a new piece", #bounced == 8, #bounced)

    -- Hits
    SpellLook.clear()
    local sent, before = {}, SpellLook.onImpact
    SpellLook.onImpact = function(elements, color, x, y, size) table.insert(sent, {elements, x, size}) end
    local bullet = {elements = {"Fire"}, color = {1, 1, 1}, impactSize = 20}
    setmetatable(bullet, {__index = require "forms.form"})
    bullet:showImpact(5, 6)
    check("a hit shows and is told to the others", SpellLook.impactCount() == 1 and #sent == 1 and sent[1][3] == 20)
    bullet.impactSize = nil
    bullet:showImpact(5, 6)
    check("a burst has none, it is one itself", SpellLook.impactCount() == 1)
    bullet.impactSize, bullet.held = 20, true
    bullet:showImpact(5, 6) bullet:showImpact(5, 6)
    check("a held laser doesnt pile them up", SpellLook.impactCount() == 2)
    for i = 1, 200 do SpellLook.impact(nil, {1, 1, 1}, 0, 0, 10) end
    check("only so many at once", SpellLook.impactCount() <= 80)
    SpellLook.update(2)
    check("they are gone soon", SpellLook.impactCount() == 0)
    SpellLook.onImpact = before
    local fine = pcall(function()
        SpellSync.applyImpacts({list = {{x = 1, y = 2, s = 20, c = {1, 0, 0}, e = {"Frost"}}, {x = "a"}, {x = 1, y = 2, s = 9e9, c = {1, 1, 1}, e = "x"}, 5 and {}}})
        SpellLook.drawImpacts()
    end)
    check("a joined computer shows them, bad ones are left out", fine and SpellLook.impactCount() == 2, SpellLook.impactCount())
    SpellLook.clear()
    initVars()
end


function Tests.ownState()
    section = "ownState"
    -- A joined player's own state and everyone's look from the host(see network/stateSync)
    local StateSync = require "network.stateSync"
    local Players = require "entities.players"
    local Player = require "entities.player"
    local Inventories = require "items.inventories"
    local Equipments = require "items.equipments"
    local binser = require "libraries.binser.binser"
    initVars()
    local me = Players.localPlayer
    local host = Player:new(me.body:getX() + 50, me.body:getY())
    host.name = "HostCopy"
    host.level, host.xp, host.statPoints = me.level + 2, 7, 4
    host.hpBar.currentHP = 12
    host.stats.strength = (host.stats.strength or 0) + 3
    local vitals = StateSync.vitalsOf(host)
    local bag = me.inventory
    StateSync.applyVitals(me, vitals)
    check("health, level and XP come from the host", me.hpBar.currentHP == 12 and me.level == host.level and me.xp == 7)
    StateSync.applyVitals(me, {dead = true, deathTimer = 2, hp = 0})
    check("dying on the host dies here", me:isDead() and me.hpBar.currentHP == 0)
    StateSync.applyVitals(me, {dead = false, hp = 50})
    check("respawning on the host respawns here", not me:isDead() and me.hpBar.currentHP == 50)
    StateSync.applyVitals(me, "junk")
    check("broken vitals change nothing", me.hpBar.currentHP == 50)

    Inventories.addStack(host.inventory, {item = "Dirt", count = 9})
    host.equipment.head = {item = "CopperHelmet", count = 1}
    local ScreenSync = require "network.screenSync"
    ScreenSync.reset()
    ScreenSync.agree(ScreenSync.ownOf(host))
    local dirt = 0
    for i = 1, me.inventory.size do
        local slot = me.inventory.slots[i]
        if slot and slot.item == "Dirt" then dirt = dirt + slot.count end
    end
    check("the bag comes from the host, in place", me.inventory == bag and dirt == 9)
    check("the gear comes from the host", me.equipment.head and me.equipment.head.item == "CopperHelmet")
    check("stats and their points come from the host", me.statPoints == 4
        and (host.stats.strength == nil or me.stats.strength == host.stats.strength))
    ScreenSync.agree({inventory = "junk"})
    check("broken items change nothing", me.equipment.head and me.equipment.head.item == "CopperHelmet")
    ScreenSync.reset()

    local other = Player:new(me.body:getX() - 50, me.body:getY())
    StateSync.applyLook(other, binser.serialize(Equipments.toData(host.equipment)))
    check("another player wears what it wears on the host", other.equipment.head and other.equipment.head.item == "CopperHelmet")
    local pushed = pcall(function() other:push(10, -5) end)
    check("a player without a computer to tell is pushed as before", pushed)
    host:destroy()
    other:destroy()
end


function Tests.screens()
    section = "screens"
    -- A joined player's screens change its copy, the host takes the result(see network/screenSync)
    local ScreenSync = require "network.screenSync"
    local Inventories = require "items.inventories"
    local Players = require "entities.players"
    initVars()
    local me = Players.localPlayer
    local px, py = me:mapCenter()
    local cx, cy = math.floor(px) + 1, math.floor(py)
    map:set(cx, cy, map:newBlock("WoodenChest", cx, cy))
    local chest = map:get(cx, cy)
    Inventories.add(chest.inventory, "Dirt", 5)
    local function count(inventory, item)
        local n = 0
        for i = 1, inventory.size do
            local slot = inventory.slots[i]
            if slot and slot.item == item then n = n + slot.count end
        end
        return n
    end

    -- What the joined computer would send after taking the dirt out of the chest
    local base, blockBase = ScreenSync.ownOf(me), ScreenSync.contentsOf(chest)
    local function moved()
        local copy = map:newBlock("WoodenChest", cx, cy)
        ScreenSync.applyContents(copy, blockBase)
        local stack = copy.inventory.slots[1]
        copy.inventory.slots[1] = false
        local before = me.inventory.slots[12]
        me.inventory.slots[12] = stack
        local own = ScreenSync.ownOf(me)
        me.inventory.slots[12] = before
        return {base = base, own = own, block = {x = cx, y = cy, base = blockBase, contents = ScreenSync.contentsOf(copy)}}
    end
    local message = moved()
    check("a screen's change is sent from what it started on", count(me.inventory, "Dirt") == 0)

    local stale = moved()
    Inventories.add(chest.inventory, "Stone", 1)        -- Someone else used the chest meanwhile
    check("a change to a block someone else changed is refused", not ScreenSync.take(me, stale)
        and count(chest.inventory, "Dirt") == 5 and count(me.inventory, "Dirt") == 0)
    Inventories.remove(chest.inventory, "Stone", 1)

    Inventories.add(me.inventory, "Stone", 1)           -- Picked something up meanwhile
    check("a change from a bag that changed is refused", not ScreenSync.take(me, message) and count(chest.inventory, "Dirt") == 5)
    Inventories.remove(me.inventory, "Stone", 1)

    check("a change from what the host has is taken", ScreenSync.take(me, message))
    check("the item left the chest and is in the bag", count(chest.inventory, "Dirt") == 0 and count(me.inventory, "Dirt") == 5)
    check("the chest is the same chest", map:get(cx, cy) == chest)

    local far = moved()
    far.base = ScreenSync.ownOf(me)
    far.block.x = cx + 40
    check("a block out of reach isnt changed", not ScreenSync.take(me, far))

    local broken = {base = ScreenSync.ownOf(me), own = {inventory = "no"}}
    check("a broken change changes nothing", not ScreenSync.take(me, broken) and count(me.inventory, "Dirt") == 5)

    -- A furnace's own work doesnt make a screen's change look stale
    map:set(cx, cy, map:newBlock("Forge", cx, cy))
    local forge = map:get(cx, cy)
    forge.input = {item = "CopperOre", count = 3}
    local before = ScreenSync.contentsOf(forge)
    forge.progress, forge.burn = forge.progress + 1.5, 4
    check("a furnace working is still what the screen started on", ScreenSync.same(before, ScreenSync.contentsOf(forge)))
    ScreenSync.applyContents(forge, {input = {item = "CopperOre", count = 1}, fuel = false, output = false})
    check("a screen's change keeps the furnace's progress", forge.input.count == 1 and forge.progress == 1.5 and forge.burn == 4)

    -- Crafting from a joined computer is asked of the host
    local Crafting = require "items.crafting"
    local asked = nil
    local saved = Crafting.askHost
    Crafting.askHost = function(recipe, times) asked = times return true end
    check("crafting joined makes nothing here and asks the host", Crafting.craft(me, RECIPE_REGISTRY[1], 2) == 0 and asked == 2)
    Crafting.askHost = saved
    ScreenSync.reset()
    initVars()
end


function Tests.windups()
    section = "windups"
    -- A joined computer shows its own wind-up at once and the others' as the host says(see magic/playerCasting)
    local PlayerCasting = require "magic.playerCasting"
    local PlayerSync = require "network.playerSync"
    local Spellbooks = require "magic.spellbooks"
    local Players = require "entities.players"
    local Player = require "entities.player"
    initVars()
    local me = Players.localPlayer
    local spell = Spellbooks.selectedEntry(me.spellbook).spell
    local x, y = me.body:getWorldCenter()
    me.command = {aimX = x + 100, aimY = y, keys = {}}
    local inputs = {{id = "cast", spell = spell, aim = "mouse", pressed = true}}
    me.castPreview = true
    local mana, circles = me.manaBar.currentMana, #spells.spells
    for i = 1, 120 do
        PlayerCasting.update(me, inputs, 1 / 60)
    end
    check("a shown cast builds its circle", #me.casts == 1 and (me.casts[1].phase == "building" or me.casts[1].phase == "waiting"))
    check("a shown cast never goes off", #spells.spells == circles and me.manaBar.currentMana == mana)

    -- The host's wind-up, shown on another computer's copy
    me.castPreview = nil
    PlayerCasting.release(me)
    PlayerCasting.update(me, inputs, 1 / 60)
    PlayerCasting.update(me, inputs, 1 / 60)
    local list = PlayerSync.windupsOf(me)
    check("the host sends a wind-up being built", #list == 1 and list[1].i == "cast" and list[1].k > 0)
    local copy = Player:new(x + 300, y)
    copy.command = {aimX = x + 400, aimY = y, keys = {}}
    PlayerSync.applyWindups(copy, list)
    check("the copy builds the same circle", #copy.casts == 1 and copy.casts[1].phase == "building"
        and math.abs(copy.casts[1].clock - list[1].k) < 1e-9)
    local first = copy.casts[1]
    PlayerCasting.follow(copy, 0.01)
    check("the copy's circle builds on between snapshots", first.clock > list[1].k)
    PlayerSync.applyWindups(copy, list)
    check("the same circle again keeps its timeline", copy.casts[1] == first)
    PlayerSync.applyWindups(copy, {})
    check("a circle the host finished or dropped goes", #copy.casts == 0)
    PlayerSync.applyWindups(copy, {{i = "cast", s = "junk", k = 0, v = 1}, "junk"})
    check("a broken wind-up shows nothing", #copy.casts == 0)
    copy:destroy()
    PlayerCasting.release(me)
    initVars()
end


function Tests.chat()
    section = "chat"
    -- What a chat line may hold(see ui/chat)
    local Chat = require "ui.chat"
    check("spaces around a line go", Chat.clean("  hi  ") == "hi")
    check("control characters become spaces", Chat.clean("hi\tall") == "hi all")
    check("an empty line isnt sent", Chat.clean("   ") == nil and Chat.clean(nil) == nil and Chat.clean(5) == nil)
    check("a long line is cut", #Chat.clean(string.rep("a", 500)) == Chat.MAX_LENGTH)
    check("offline there is nobody to tell", pcall(Chat.say, "hello") and #Chat.lines() == 0)
end


function Tests.session()
    section = "session"
    -- Hosting and joining from the multiplayer screen(see network/session)
    local Session = require "network.session"
    local Net = require "network.net"
    local Players = require "entities.players"
    local savedWorld = currentWorld
    local world = "__test_session__"
    deleteWorld(world)
    local missing, why = Session.host({mode = "host", world = "__no_such_world__", name = "Ada", port = 22198, maxPlayers = 2})
    check("hosting a world that isnt there says so", not missing and why ~= nil and Net.role == "offline")
    initVars()
    saveScene(world)
    local savedState = game_state
    local ok = Session.host({mode = "host", world = world, name = "Ada", port = 22198, maxPlayers = 2})
    check("hosting from the screen plays the world", ok and Net.role == "host" and game_state == IN_WORLD_STATE
        and currentWorld == world)
    local owner = Players.localPlayer
    check("the host is shown by the name it typed", owner.name == "Ada" and Net.name == "Ada")
    check("the host keeps the owner's files", playerFolder(world, owner):match("/" .. OWNER_NAME .. "$") ~= nil)
    local taken = table.concat(Net.takenNames(), ",")
    check("no joiner can take the owner's folder", taken:find(OWNER_NAME, 1, true) ~= nil)
    Net.stop()
    game_state = MULTIPLAYER_STATE      -- Joining starts from the multiplayer screen
    local joined, joinWhy = Session.join({mode = "join", name = "Bo", address = "localhost", port = 22199})
    check("joining waits for the host", joined and Net.role == "client")
    Net.stop("Cancelled")
    check("a cancelled join goes offline saying so", Net.role == "offline" and Net.status == "Cancelled")
    Net.status = nil
    deleteWorld(world)
    currentWorld = savedWorld
    game_state = savedState
    initVars()
end


function Tests.enemyLevels()
    section = "enemy levels"
    -- A level makes an enemy tougher and hit harder past its stat points, and being shot brings it over
    local Players = require "entities.players"
    local Levels = require "components.stats.levels"
    local CombatStats = require "components.stats.combatStats"
    initVars()
    local player = Players.localPlayer
    local x, y = player.body:getWorldCenter()
    local function at(name, level)
        local e = ENTITY_REGISTRY[name]:new(x + 300, y)
        Levels.setLevel(e, level, e.build)
        e.combatStats = CombatStats(e)
        return e
    end
    local low, high = at("Zombie", 1), at("Zombie", 10)
    check("level 1 has its base", low.hpBar.maxHP == ZOMBIE_HP and low.combatStats.touchScale == 1, low.hpBar.maxHP)
    check("level 10 is far tougher", high.hpBar.maxHP > low.hpBar.maxHP * 4.5, high.hpBar.maxHP)
    check("and hits over twice as hard", high:touchDamage() > low:touchDamage() * 2, high:touchDamage())
    check("full health stays full", math.abs(high.hpBar.currentHP - high.hpBar.maxHP) < 0.01)
    high.combatStats = CombatStats(high)
    check("working it out again changes nothing", math.abs(high.hpBar.maxHP - at("Zombie", 10).hpBar.maxHP) < 0.01)
    check("spells get stronger too", at("ApprenticeMage", 10).combatStats.spellDamage > at("ApprenticeMage", 1).combatStats.spellDamage)
    check("bosses keep their own numbers", ENTITY_REGISTRY.KnightLord.scales == false and ENTITY_REGISTRY.ShieldKnight.scales == true)

    -- A range around the area's level, never under what a structure asks for
    local lowest, highest = Levels.range(10)
    check("level 10 is 6 to 14", lowest == 6 and highest == 14, lowest .. " to " .. highest)
    lowest, highest = Levels.range(1)
    check("the start is 1 to 2", lowest == 1 and highest == 2, lowest .. " to " .. highest)
    lowest, highest = Levels.range(10, 10)
    check("a structure's least level holds", lowest == 10 and highest == 14, lowest .. " to " .. highest)
    check("nothing goes past the top", select(2, Levels.range(MAX_LEVEL)) == MAX_LEVEL)
    local met = {}
    for i = 1, 500 do met[Levels.roll(10)] = true end
    local all = not met[5] and not met[15]
    for level = 6, 14 do all = all and met[level] end
    check("every level of the range comes up", all)
    local again = at("Zombie", 10)
    Levels.setLevel(again, 1, again.build)
    again.combatStats = CombatStats(again)
    check("back to level 1 takes its points back", again.hpBar.maxHP == ZOMBIE_HP, again.hpBar.maxHP)
    -- Real guards, and a slime's halves stay its level
    map.pendingGuards = {}
    local count = #map.enemies.enemies
    for i = 1, 12 do table.insert(map.pendingGuards, {entity = "Zombie", tx = math.floor(x / TILE_SIZE), ty = math.floor(y / TILE_SIZE), id = "none", level = 20, least = 18}) end
    require("world_utils.structures").spawnGuards()
    local fine, kinds, different = true, {}, 0
    for i = count + 1, #map.enemies.enemies do
        local level = map.enemies.enemies[i].level
        fine = fine and level >= 18 and level <= 28
        if not kinds[level] then kinds[level], different = true, different + 1 end
    end
    check("guards of one structure differ", #map.enemies.enemies == count + 12 and fine and different > 1, different)

    -- Everything on the screen is on its way, right to the edge and no further
    local edgeX, edgeY = SCREEN_X / 2, SCREEN_Y / 2
    check("an enemy at the edge of the screen notices", low:notices(edgeX, 0) and low:notices(-edgeX, edgeY))
    check("one well past it doesnt", not low:notices(edgeX + 3 * TILE_SIZE, 0) and not low:notices(0, edgeY + 3 * TILE_SIZE))
    low.hunts = true
    check("one of the night hunts from anywhere", low:notices(edgeX + 15 * TILE_SIZE, 0))
    low.hunts = nil
    check("and appears where it can move", NIGHT_SPAWN_MAX_DISTANCE < edgeX / TILE_SIZE + CAMERA_RENDER_OFFSET
        and NIGHT_SPAWN_MAX_DISTANCE > SPAWN_MIN_DISTANCE)
    check("enemies that notice are in the active area", ENEMY_SIGHT[1] <= edgeX + CAMERA_RENDER_OFFSET * TILE_SIZE)
    for i, name in ipairs({"Zombie", "ApprenticeMage", "Beetle"}) do
        for j, columns in ipairs({SCREEN_X / 2 / TILE_SIZE - 1, SCREEN_X / 2 / TILE_SIZE + 4}) do
            local e = ENTITY_REGISTRY[name]:new(x + columns * TILE_SIZE, y)
            e.keepLoaded = function() return true end
            e.wanderTime = 100      -- A beetle that doesnt notice rests
            e:update(1 / 60)
            local comes = e.body:getLinearVelocity() < -1
            check(name .. (j == 1 and " comes from the edge of the screen" or " doesnt from off it"), comes == (j == 1))
            e:destroy()
        end
    end

    local before = player.hpBar.maxHP
    player.level = 10
    player.combatStats = CombatStats(player)
    check("a player's level alone gives no health", player.hpBar.maxHP == before, player.hpBar.maxHP)

    -- Shot from past their sight, standing next to the player's loaded ground
    for i, name in ipairs({"Zombie", "ApprenticeMage", "SkeletonArcher"}) do
        local far = ENTITY_REGISTRY[name]:new(x + 20 * TILE_SIZE, y)
        far:update(1 / 60)
        local still = far.body:getLinearVelocity()
        far:damage(1, nil, nil, player)
        far:update(1 / 60)
        local moving = far.body:getLinearVelocity()
        check(name .. " comes when it is shot from far away", math.abs(still) < 1 and moving < -1, still .. " / " .. moving)
        far:destroy()
    end
    initVars()
end


function Tests.structureLooks()
    section = "structureLooks"
    -- The pieces that dress the early structures up: nothing in the way, and what they stand on is there
    local Structures = require "world_utils.structures"
    initVars()
    local bad, uneven, floating, stuck, holes = {}, {}, {}, {}, {}
    local function look(def, layout, label)
        local rows = layout.blueprint
        local w, h = #rows[1], #rows
        local function entryAt(c, r) return rows[r] and def.legend[rows[r]:sub(c, c)] end
        local function solid(c, r)
            local char = rows[r] and rows[r]:sub(c, c) or ""
            local entry = def.legend[char]
            if entry == nil then     -- What the world has there: rock around a cave, the ground under a surface one
                return def.where == "cave" or r >= (layout.ground or 1)
            elseif type(entry) == "table" then
                return (entry.ore or entry.filler or entry.glyph) and true or false
            end
            return entry == "Bog" or (entry and BLOCK_REGISTRY[entry].solid ~= false) or false
        end
        for r, row in ipairs(rows) do
            if #row ~= w then table.insert(uneven, label .. " " .. r) end
            for c = 1, w do
                local name = entryAt(c, r)
                if type(name) == "string" then
                    local class = BLOCK_REGISTRY[name]
                    if class == nil or BLOCK_TILES[map:newBlock(name, 1, 1).tile] == nil then table.insert(bad, name) end
                    -- On the floor: a solid block under it, on the ceiling over it
                    if class ~= nil and class.replaceable and class.needsSupport and name ~= "CampPost" and not solid(c, name == "SlimeDrip" and r - 1 or r + 1) then
                        table.insert(floating, label .. " " .. name .. " " .. c .. "," .. r)
                    end
                    if name == "Torch" and not (solid(c - 1, r) or solid(c + 1, r) or solid(c, r + 1)) then
                        table.insert(floating, label .. " Torch " .. c .. "," .. r)
                    end
                end
                if def.boss ~= nil and row:sub(c, c) == "," and c < 40 then
                    for dr = -1, 1 do for dc = -1, 1 do
                        if rows[r + dr] and rows[r + dr]:sub(c + dc, c + dc) == " " then table.insert(holes, label .. " " .. c .. "," .. r) end
                    end end
                end
            end
        end
        -- On foot: walk, fall, or jump at most 4 up and 4 across, two tiles tall
        local function free(c, r) return c >= 1 and c <= w and not solid(c, r) and not solid(c, r - 1) end
        local function stands(c, r) return free(c, r) and solid(c, r + 1) end
        local out, back = {}, {}
        local function key(c, r) return r * 1000 + c end
        for r = 1, h do for c = 1, w do
            if stands(c, r) then
                -- A jump rises and drifts sideways in any order, then falls
                local air, seen = {{c, r}}, {[key(c, r)] = true}
                while #air > 0 do
                    local at = table.remove(air)
                    local fall = at[2]
                    while fall < h and free(at[1], fall + 1) do fall = fall + 1 end
                    if at[1] ~= c and stands(at[1], fall) then
                        local a, b = key(c, r), key(at[1], fall)
                        out[a], back[b] = out[a] or {}, back[b] or {}
                        table.insert(out[a], b)
                        table.insert(back[b], a)
                    end
                    for i, step in ipairs({{0, -1}, {-1, 0}, {1, 0}}) do
                        local x, y = at[1] + step[1], at[2] + step[2]
                        if math.abs(x - c) <= 4 and r - y <= 4 and not seen[key(x, y)] and free(x, y) then
                            seen[key(x, y)] = true
                            table.insert(air, {x, y})
                        end
                    end
                end
            end
        end end
        local function spread(links)
            local seen, queue = {}, {}
            for r = 1, h do for i, c in ipairs({1, w}) do
                if stands(c, r) and (def.where == "cave" or r <= layout.ground) then seen[key(c, r)] = true table.insert(queue, key(c, r)) end
            end end
            for r = 1, layout.ground or 0 do for c = 1, w do      -- A shaft is walked into from above
                if stands(c, r) and def.where == "surface" and rows[r]:sub(c, c) == "." and not seen[key(c, r)] then seen[key(c, r)] = true table.insert(queue, key(c, r)) end
            end end
            if def.name == "ToadHollow" then for r = 1, h do if stands(42, r) then seen[key(42, r)] = true table.insert(queue, key(42, r)) break end end end
            if #queue == 0 then      -- A pocket closed off by the rock is dug into: from its middle
                for r = 1, h do for c = math.floor(w / 2) - 3, math.floor(w / 2) + 3 do
                    if stands(c, r) then seen[key(c, r)] = true table.insert(queue, key(c, r)) end
                end end
            end
            while #queue > 0 do
                for i, next in ipairs(links[table.remove(queue)] or {}) do
                    if not seen[next] then seen[next] = true table.insert(queue, next) end
                end
            end
            return seen
        end
        local there, home = spread(out), spread(back)
        for r = 1, h do for c = 1, w do
            local entry = entryAt(c, r)
            if type(entry) == "table" and (entry.chest or entry.glyph or entry.guard or entry.altar) then
                local ok = false
                for dr = -1, 2 do for dc = -2, 2 do ok = ok or (there[key(c + dc, r + dr)] and home[key(c + dc, r + dr)]) end end
                if not ok then table.insert(stuck, label .. " " .. rows[r]:sub(c, c) .. " " .. c .. "," .. r) end
            end
        end end
    end
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        look(def, def, def.name)
        for j, layout in ipairs(def.layouts or {}) do
            look(def, layout, def.name .. " " .. j)
            local function chests(rows)
                local n = 0
                for r, row in ipairs(rows) do for c = 1, #row do
                    local entry = def.legend[row:sub(c, c)]
                    if type(entry) == "table" and (entry.chest or entry.glyph or entry.altar) then n = n + 1 end
                end end
                return n
            end
            check(def.name .. " " .. j .. " has the guards and rewards of its first shape", layout.guardCount == def.guardCount and chests(layout.blueprint) == chests(def.blueprint), layout.guardCount .. " guards")
            if def.find ~= nil then check(def.name .. "'s layouts are as wide as it", #layout.blueprint[1] == #def.blueprint[1]) end
        end
    end
    check("every blueprint block has its art", #bad == 0, table.concat(bad, " "))
    check("every blueprint is a rectangle", #uneven == 0, table.concat(uneven, ", "))
    check("nothing in them floats", #floating == 0, table.concat(floating, ", "))
    check("everything in them can be walked to and left again", #stuck == 0, table.concat(stuck, ", "))
    check("no hall has a hole in its walls", #holes == 0, table.concat(holes, ", "))

    -- The ground under a camp is the one around it
    local camp
    for i, def in ipairs(STRUCTURE_REGISTRY) do if def.name == "RuinedCamp" then camp = def end end
    local at    -- One of its foundation cells, tiles from its corner
    for r, row in ipairs(camp.blueprint) do for c = 1, #row do
        local entry = camp.legend[row:sub(c, c)]
        if type(entry) == "table" and entry.filler then at = {c - 1, r - 1} end
    end end
    local function under(biome)
        local found = {def = camp, layout = camp, id = "Camp:1", tx = 0, ty = 0, w = #camp.blueprint[1], h = #camp.blueprint, cell = 1, biome = biome, depth = 0, extra = 0}
        return Structures.cells(found, at[1], at[2], at[1], at[2])[1].entry
    end
    check("a desert camp stands on sand", under("Desert") == "Sand")
    check("a plains camp on dirt", under("Plains") == "Dirt")

    -- A crate falls away with the floor under it, a block can be put where a shelf hangs
    map:emptyMap()
    for x = 49, 51 do for y = 50, 52 do map:set(x, y, nil) end end
    map:set(50, 50, map:newBlock("StoneBricks", 50, 50))
    map:set(50, 51, map:newBlock("CampCrates", 50, 51))
    map:get(50, 50):breakApart()
    check("a crate falls with its floor", map:get(50, 51) == nil)
    check("roof edges drop roof slates, thatch its straw", map:newBlock("TowerRoofLeft", 1, 1):dropItem() == "TowerRoof"
        and map:newBlock("CampThatch", 1, 1):dropItem() == "PlantFiber" and map:newBlock("CampPost", 1, 1):dropItem() == "CampPost")
    check("a decoration is in the way of a block", not BLOCK_REGISTRY.TowerShelf.replaceable)
    initVars()
end


function Tests.structuresAway()
    section = "structuresAway"
    -- The late structures stay away from the start 
    local Structures = require "world_utils.structures"
    initVars()
    local keptSeed = map.seed
    local away = {KnightCastle = CASTLE_AWAY, PhoenixFortress = FORTRESS_AWAY, ToadHollow = TOAD_HOLLOW_AWAY}
    local function count()
        -- How many of them are too close, and how many there are at all
        local close, all = 0, 0
        for i = 1, 12 do
            map.seed = i * 977 + 5
            for j, found in ipairs(Structures.inArea(-3000, -3000, 3000, 6000)) do
                local least = away[found.def.name]
                if least ~= nil then
                    all = all + 1
                    close = close + (math.abs(found.tx + math.floor(found.w / 2)) < least and 1 or 0)
                end
            end
        end
        return close, all
    end
    local close, all = count()
    check("none of the late structures is near the start", close == 0)
    check("they are still in the world", all > 12)
    map.seed = keptSeed
    initVars()
end


function Tests.rootedFlora()
    section = "rootedFlora"
    -- Every tree and plant stands on ground, none hang over a cave that opens to the surface
    local Generator = require "world_utils.generator"
    local Flora = require "world_utils.flora"
    local grows = {}
    for name, species in pairs(Flora.SPECIES) do
        grows[species.trunk] = true
        if species.rare ~= nil then grows[species.rare] = true end
    end
    local settings = {biomeWidth = 400, dayLength = DAY_LENGTH}
    local standing, floating, openings = 0, 0, 0
    for i = 1, 4 do
        local seed = i * 977
        for tx = -1500, 1500 do
            local row = Generator.surfaceRow(tx, seed, settings)
            local open = Generator.tile(tx, row, seed, 5000, settings) == nil
            openings = openings + (open and 1 or 0)
            if grows[Generator.tile(tx, row - 1, seed, 5000, settings)] then
                standing, floating = standing + (open and 0 or 1), floating + (open and 1 or 0)
            end
        end
    end
    check("trees and plants still grow", standing > 1000)
    check("caves still open to the surface", openings > 0)
    check("nothing grows over an opening", floating == 0)
end


function Tests.explored()
    section = "explored"
    -- The map only shows what was lit on the screen, and remembers it
    local Explored = require "world_utils.explored"
    local binser = require "libraries.binser.binser"
    local Lighting = require "world_utils.lighting"
    initVars()
    local light = {}
    local kept = Lighting.at
    Lighting.at = function(x, y) return 0, light[math.floor(x / TILE_SIZE)] or 0, 0 end
    local function cell(tx, ty) return tx + map.center.x + 1, map.center.y + 1 - ty end
    local ore = {name = "TestOre", ore = {color = {1, 0.5, 0, 1}}}
    local blocks = {}
    local stub = setmetatable({seen = false, peek = function(self, mx, my) return blocks[mx .. "," .. my], true end}, {__index = map})
    stub.seen = {chunks = {}, colors = {}, numbers = {}}
    with({map = stub}, function()
        local dark, lit = {cell(2, -3)}, {cell(3, -3)}
        blocks[dark[1] .. "," .. dark[2]], blocks[lit[1] .. "," .. lit[2]] = ore, ore
        light[2], light[3] = MAP_SEEN_LIGHT * 0.9, MAP_SEEN_LIGHT
        Explored.look(0, -5 * TILE_SIZE, 6 * TILE_SIZE, 0)
        check("an ore in the dark isnt on the map", Explored.colorAt(dark[1], dark[2]) == nil)
        local c = Explored.colorAt(lit[1], lit[2])
        check("a lit one is, in its color", c ~= nil and c[1] == 1 and math.abs(c[2] - 0.5) < 0.01 and c[3] == 0)
        check("off the screen nothing is", Explored.colorAt(cell(3, 4)) == nil)
        blocks[lit[1] .. "," .. lit[2]] = nil
        light[3] = 0
        Explored.look(0, -5 * TILE_SIZE, 6 * TILE_SIZE, 0)
        check("dug out in the dark it keeps its look", Explored.colorAt(lit[1], lit[2])[1] == 1)
        local saved = Explored.toData()
        Explored.fromData(binser.deserialize(binser.serialize(saved))[1])
        check("a save keeps it", Explored.colorAt(lit[1], lit[2])[1] == 1 and Explored.colorAt(dark[1], dark[2]) == nil)
        light[3] = 1
        Explored.look(0, -5 * TILE_SIZE, 6 * TILE_SIZE, 0)
        check("seen again it is air", Explored.colorAt(lit[1], lit[2])[1] < 0.2)
        Explored.fromData(nil)
        check("a new world starts unknown", Explored.colorAt(lit[1], lit[2]) == nil)
    end)
    Lighting.at = kept
    initVars()
end


function Tests.dayAndNight()
    section = "day and night"
    -- On the surface zombies and skeletons only come at night, slimes and beetles by day
    local Players = require "entities.players"
    local Spawner = require "world_utils.spawner"
    local WorldClock = require "world_utils.worldClock"
    local Generator = require "world_utils.generator"
    initVars()
    local player = Players.localPlayer
    local x, y = player.body:getWorldCenter()
    local gentle = {Beetle = true, SmallSlime = true, Slime = true, BigSlime = true}
    for i, name in ipairs({"Plains", "Desert", "Snow", "Marsh"}) do
        local day, night, wrong = 0, 0, nil
        for j, entry in ipairs(BIOME_REGISTRY[name].spawns) do
            if entry.where == "surface" then
                day = day + (entry.time == "day" and 1 or 0)
                night = night + (entry.time == "night" and 1 or 0)
                if (entry.time == "day") ~= (gentle[entry.entity] == true) or entry.time == nil then wrong = entry.entity end
            end
        end
        check(name .. " has creatures for day and night", day >= 2 and night >= 2 and wrong == nil, wrong)
    end

    local noon, midnight = 0.5 * WorldClock.dayLength(), 0
    local surface = Generator.surfaceRow(math.floor(x / TILE_SIZE), map.seed, map.settings) * TILE_SIZE
    map.time = midnight
    local interval, cap = Spawner.limits(x, surface - TILE_SIZE)
    check("nights are fuller", WorldClock.isNight() and interval == NIGHT_SPAWN_INTERVAL and cap == NIGHT_SPAWN_CAP and cap > SPAWN_CAP)
    interval, cap = Spawner.limits(x, surface + 40 * TILE_SIZE)
    check("but not underground", interval == SPAWN_INTERVAL and cap == SPAWN_CAP)
    map.time = noon
    interval, cap = Spawner.limits(x, surface - TILE_SIZE)
    check("days are as they were", not WorldClock.isNight() and interval == SPAWN_INTERVAL and cap == SPAWN_CAP)

    -- Leaving when its time is over: only off the screen, and only the ones of the other half of the day
    local gone = {}
    local function stand(hours, columns)
        local e = {spawned = true, hours = hours, isAwake = function() return false end,
            body = {getWorldCenter = function() return x + columns * TILE_SIZE, y end}}
        e.destroy = function() gone[e] = true end
        return e
    end
    local off, near = SPAWN_MIN_DISTANCE + 5, 10
    local nightOff, nightNear, dayOff, anyOff = stand("night", off), stand("night", near), stand("day", off), stand(nil, off)
    with({map = setmetatable({enemies = {enemies = {nightOff, nightNear, dayOff, anyOff}}}, {__index = map})}, function()
        Spawner.despawn(SPAWN_LEAVE_TIME + 0.1)
        check("a night creature off the screen leaves by day", gone[nightOff] == true)
        check("one in sight stays", not gone[nightNear])
        check("day creatures and those of any time stay", not gone[dayOff] and not gone[anyOff])
    end)

    -- A hunter that gets no closer makes room for another, off the screen only
    map.time = midnight
    local lost, coming, seen = stand("night", off), stand("night", off), stand("night", near)
    lost.hunts, coming.hunts, seen.hunts = true, true, true
    local columns = off
    coming.body.getWorldCenter = function() return x + columns * TILE_SIZE, y end
    gone = {}
    with({map = setmetatable({enemies = {enemies = {lost, coming, seen}}}, {__index = map})}, function()
        for second = 1, HUNT_GIVE_UP_TIME + SPAWN_LEAVE_TIME + 2 do
            columns = math.max(off - second * 3, 1)
            Spawner.despawn(1)
        end
        check("a stuck hunter off the screen is replaced", gone[lost] == true)
        check("one on its way or in sight isnt", not gone[coming] and not gone[seen])
    end)

    -- Climbing what is in the way: 3 blocks, a castle knight 1
    local walker, knight = ENTITY_REGISTRY.Zombie:new(x, y), ENTITY_REGISTRY.ShieldKnight:new(x, y)
    local wall = 0
    local feet = y + walker.height / 2 - 4
    with({map = setmetatable({solidAt = function(self, ax, ay) return ax > x and ay > feet - wall * TILE_SIZE + 1 or nil end}, {__index = map})}, function()
        walker.grounded, knight.grounded = true, true
        check("nothing in the way, no jump", walker:stepUp(1) == nil)
        wall = 1
        local low = walker:stepUp(1)
        check("a block gets the usual hop", low == -walker.movement.jumpHeight and knight:stepUp(1) ~= nil)
        wall = 3
        local tall = walker:stepUp(1)
        check("three blocks get a jump that high", tall ~= nil and tall ^ 2 / (2 * GRAVITY) > 3 * TILE_SIZE, tall)
        check("a knight doesnt climb that", knight:stepUp(1) == nil)
        wall = 4
        check("four are too many", walker:stepUp(1) == nil)
        walker.grounded = false
        wall = 1
        check("no jumping in the air", walker:stepUp(1) == nil)
    end)
    walker:destroy()
    knight:destroy()
    map.time = noon

    -- The beetle: runs at a player close by, a hit puts it on its back where it is harmless
    local beetle = ENTITY_REGISTRY.Beetle:new(x + 4 * TILE_SIZE, y)
    beetle.keepLoaded = function() return true end      -- No ground is loaded here
    beetle:update(1 / 60)
    check("a beetle comes at a player close by", beetle.body:getLinearVelocity() < -1 and beetle.contactDamage == BEETLE_TOUCH)
    beetle:damage(1, nil, nil, player)
    beetle:update(1 / 60)
    check("a hit flips it, harmless", beetle.flipTime > 0 and beetle.contactDamage == 0 and beetle:touchDamage() == 0)
    local state = beetle:netState()
    local copy = ENTITY_REGISTRY.Beetle:new(x, y)
    copy:applyNetState(state)
    check("a joined computer sees it flipped", state.flipped == true and copy.flipTime > 0)
    for i = 1, 90 do beetle:update(1 / 60) end
    check("then it rights itself", beetle.flipTime == 0 and beetle.contactDamage == BEETLE_TOUCH, beetle.flipTime)
    beetle:destroy()
    copy:destroy()
    initVars()
end


function Tests.looks()
    section = "looks"
    -- The looks of the windows: each has every color, switching reaches the screens and the setting keeps the others
    local Theme, Themes = require "ui.theme", require "ui.themes"
    local first = Theme.look.name
    local write, read, saved = writeData, readData, {volume = 0.4}
    writeData = function(path, data) saved = data end
    readData = function() return saved end
    local keys = {}
    for i, look in ipairs(Themes.list) do
        for key in pairs(look.colors) do
            keys[key] = true
        end
    end
    local missing = {}
    for i, look in ipairs(Themes.list) do
        for key in pairs(keys) do
            if look.colors[key] == nil then
                table.insert(missing, look.name .. "." .. key)
            end
        end
    end
    check("every look has every color", #missing == 0, table.concat(missing, ", "))

    local kept = Theme.COLORS.panel
    Theme.set("grimoire")
    check("a screen's color follows the look", kept == Theme.COLORS.panel and kept[1] == Themes.byName.grimoire.colors.panel[1])
    local yellow = {1, 0.9, 0.3, 1}
    check("light text is darkened on parchment", Theme.ink(yellow)[1] < 0.6)
    Theme.set("stone")
    check("and left alone on a dark look", Theme.ink(yellow) == yellow)

    Theme.set(Themes.list[1].name)
    for i = 1, #Themes.list do
        Theme.pick(1)
    end
    check("the arrows go around", Theme.look == Themes.list[1])
    Theme.pick(-1)
    check("the choice is saved next to the volume", saved.theme == Themes.list[#Themes.list].name and saved.volume == 0.4)
    Theme.set("brass")
    Theme.load()
    check("and comes back", Theme.look.name == saved.theme)
    require("world_utils.sound").setMuteUnfocused(true)
    check("a sound setting leaves the look", saved.theme == Themes.list[#Themes.list].name)
    saved = {theme = "a look from a removed mod"}
    Theme.load()
    check("an unknown look gives the default", Theme.look.name == Theme.DEFAULT)
    writeData, readData = write, read
    Theme.set(first)
end


function Tests.sleep()
    section = "sleep"
    -- Half of the players in bed at night make it morning(see world_utils/sleep)
    local Sleep = require "world_utils.sleep"
    local WorldClock = require "world_utils.worldClock"
    local Players = require "entities.players"
    local StateSync = require "network.stateSync"
    initVars({biomeWidth = 200, dayLength = DAY_LENGTH})
    currentWorld = nil
    local player = Players.localPlayer
    local mx, my = player:mapCenter()
    mx, my = math.floor(mx) + 30, math.floor(my) + 20
    for x = mx - 2, mx + 6 do
        for y = my - 1, my + 3 do map:set(x, y, nil) end
        map:set(x, my - 1, map:newBlock("Stone", x, my - 1))
    end
    local function bedAt(x)
        local bed = map:newBlock("Bed", x, my)
        map:set(x, my, bed)
        bed:placeParts()
        return bed
    end
    local bed, second = bedAt(mx), bedAt(mx + 3)
    local function run(seconds) for i = 1, math.ceil(seconds * 60) do Sleep.update(1 / 60) end end

    map.time = 0.5 * DAY_LENGTH
    bed:interact(player)
    check("by day it only becomes theirs", bed:isOf(player) and player.sleeping == nil)
    bed:interact(player)
    check("nobody sleeps by day", player.sleeping == nil)

    map.time = 0.9 * DAY_LENGTH
    map:get(mx + 1, my):interact(player)
    check("at night it lies down", player.sleeping ~= nil and player.sleeping.x == mx)
    bed:interact(player)
    check("using it again gets it up", player.sleeping == nil)
    for i, input in ipairs({"left", "jump", "cast", "place"}) do
        Sleep.lieDown(player, {x = mx, y = my})
        player.command = {[input] = true, keys = {}}
        run(0.1)
        check(input .. " gets it up", player.sleeping == nil)
    end
    player.command = {keys = {q = true}}
    Sleep.lieDown(player, {x = mx, y = my})
    run(0.1)
    check("a quick-cast gets it up", player.sleeping == nil)
    player.command = nil
    player.graceUntil = nil
    Sleep.lieDown(player, {x = mx, y = my})
    player:damage(1, 1)
    check("a hit gets it up", player.sleeping == nil)

    -- The night goes by, what it ate and its weakness stay as they were, crops grow
    local crop = nil
    for name, class in pairs(BLOCK_REGISTRY) do if class.crop ~= nil and crop == nil then crop = name end end
    local plant = crop and map:newBlock(crop, mx + 6, my)
    local grownBefore = plant and plant.growth and plant:growth()
    player.meal = {item = "x", from = map.time - 10, ends = map.time + 100}
    player.weakness = {ends = map.time + 60}
    bed:interact(player)
    run(SLEEP_TIME - 0.5)
    check("not at once", WorldClock.isNight() and player.sleeping ~= nil and Sleep.dark > 0.7)
    run(0.6)
    check("then it is morning", math.abs(WorldClock.phase() - SLEEP_WAKE) < 0.001 and not WorldClock.isNight() and player.sleeping == nil, WorldClock.phase())
    check("of the next day, not further", map.time > DAY_LENGTH and map.time < 1.3 * DAY_LENGTH)
    check("a meal isnt wasted", math.abs(player.meal.ends - map.time - 100) < 0.01 and math.abs(map.time - player.meal.from - 10) < 0.01)
    check("the weakness isnt cured", math.abs(player.weakness.ends - map.time - 60) < 0.01)
    check("crops grew", grownBefore ~= nil and plant:growth() > grownBefore, crop)
    run(SLEEP_WAKE_FADE + 0.1)
    check("the screen clears", Sleep.dark == 0)
    player.meal, player.weakness = nil, nil

    -- Three players: two have to
    local Player = require "entities.player"
    local friend = Players.add(Player:new(0, 0, "Friend"), false)
    local third = Players.add(Player:new(0, 0, "Third"), false)
    third.meal = {item = "x", from = 0, ends = 5 * DAY_LENGTH}
    map.time = 1.9 * DAY_LENGTH
    bed:interact(player)
    run(SLEEP_TIME + 1)
    check("one of three waits", WorldClock.isNight() and player.sleeping ~= nil and Sleep.dark == 0.5)
    second:interact(friend)
    check("the other lies in its own bed", friend.sleeping.x == mx + 3 and math.abs(friend.body:getX() - player.body:getX() - 3 * TILE_SIZE) < 2)
    -- What a joined computer hears, it lies down once and an old word doesnt put it back
    local vitals = StateSync.vitalsOf(friend)
    local copy = Player:new(0, 0, "Copy")
    StateSync.applyVitals(copy, vitals)
    check("a joined computer lies down too", copy.sleeping and copy.sleeping.x == mx + 3 and math.abs(copy.body:getX() - friend.body:getX()) < 2)
    Sleep.wake(copy)
    StateSync.applyVitals(copy, vitals)
    check("up is up", copy.sleeping == nil)
    copy:destroy()
    run(SLEEP_TIME + 0.1)
    check("two of three make it morning", not WorldClock.isNight() and player.sleeping == nil and friend.sleeping == nil)
    check("the one still up keeps its meal too", third.meal.ends > 5.2 * DAY_LENGTH)
    Players.remove(third)
    third:destroy()
    -- One of two is enough, and whoever is up keeps seeing
    map.time = 2.9 * DAY_LENGTH
    run(SLEEP_WAKE_FADE + 0.1)
    second:interact(friend)
    run(SLEEP_TIME - 0.5)
    check("no dark for who is up", friend.sleeping ~= nil and Sleep.dark == 0)
    run(0.6)
    check("one of two makes it morning", not WorldClock.isNight() and friend.sleeping == nil)

    -- A broken bed, a boss, and dawn on its own
    map.time = 3.9 * DAY_LENGTH
    bed:interact(player)
    second:interact(friend)
    second:destroy()
    run(0.1)
    check("a broken bed gets its sleeper up", friend.sleeping == nil and player.sleeping ~= nil)
    map.time = 4.3 * DAY_LENGTH
    run(0.1)
    check("so does the day", player.sleeping == nil)
    map.time = 4.9 * DAY_LENGTH
    local boss = ENTITY_REGISTRY.Unicorn:new(player.body:getX() + 400, player.body:getY())
    map.enemies:addEnemy(boss)
    bed:interact(player)
    check("nobody sleeps through a boss", player.sleeping == nil)
    boss:destroy()
end


function Tests.death()
    section = "death"
    -- What dying costs by the world's rule, and the bed(see world_utils/deathRules, blocks/bedBlock)
    local DeathRules = require "world_utils.deathRules"
    local Players = require "entities.players"
    local Inventories = require "items.inventories"
    local StateSync = require "network.stateSync"
    local world, keptWorld = "_deathTest", currentWorld
    local function start(rule)
        initVars({biomeWidth = 200, dayLength = DAY_LENGTH, death = rule})
        currentWorld = nil
        local player = Players.localPlayer
        Inventories.add(player.inventory, "OakWood", 12)
        player.equipment.mainHand = require("items.tools").build("Wand", {"OakRod", "CopperCore", "WoodenMote"})
        player.statsDirty = true
        player:update(0)
        return player
    end
    local function dieAndReturn(player)
        player:die()
        for i = 1, 40 do player:update(RESPAWN_TIME / 30) end
    end

    local player = start("Gentle")
    local regen = player.manaBar.manaRegen
    dieAndReturn(player)
    check("gentle: back with everything", not player:isDead() and player.hpBar.currentHP == player.hpBar.maxHP
        and player.manaBar.manaRegen == regen and Inventories.count(player.inventory, "OakWood") == 12)
    check("a world without a rule is gentle", DeathRules.of(nil).name == "Gentle" and DeathRules.of({death = "Odd"}).name == "Gentle")

    player = start("Normal")
    regen = player.manaBar.manaRegen
    dieAndReturn(player)
    check("normal: back with half", math.abs(player.hpBar.currentHP / player.hpBar.maxHP - DEATH_WEAK_START) < 0.06, player.hpBar.currentHP)
    check("normal: mana comes back slower", math.abs(player.manaBar.manaRegen - regen * DEATH_WEAK_REGEN) < 0.01, player.manaBar.manaRegen)
    check("normal: the bag stays", Inventories.count(player.inventory, "OakWood") == 12)
    local first = player.weakness.ends
    map.time = map.time + 30
    dieAndReturn(player)
    check("dying again starts it over, it doesnt stack", math.abs(player.weakness.ends - first - 30) < 0.01
        and math.abs(player.manaBar.manaRegen - regen * DEATH_WEAK_REGEN) < 0.01)
    local other = Players.localPlayer:new(0, 0, "Loaded")
    other:load(savePlayer(player))
    check("it is saved", other.weakness ~= nil and other.weakness.ends == player.weakness.ends)
    other:destroy()
    map.time = player.weakness.ends + 1
    player:update(0.01)
    player:update(0.01)
    check("and it ends", player.weakness == nil and math.abs(player.manaBar.manaRegen - regen) < 0.01)

    player = start("Hard")
    local fellX = player.body:getX()
    player:die()
    map.drops:update(0)
    local lying = 0
    for i, drop in ipairs(map.drops.list) do
        lying = lying + (drop.item == "OakWood" and math.abs(drop.body:getX() - fellX) < TILE_SIZE and drop.count or 0)
    end
    check("hard: the bag falls where it died", lying == 12 and Inventories.isEmpty(player.inventory), lying)
    check("hard: what it wears stays", player.equipment.mainHand and player.equipment.mainHand.item ~= nil)
    check("hard: weakened too", DeathRules.weakFor(player) > DEATH_WEAK_TIME)
    for i, drop in ipairs(map.drops.list) do drop.age = ITEM_LIFETIME * 10 end
    map.drops:update(0)
    check("the bag waits for its owner", #map.drops.list > 0)
    check("also after loading", map.drops:toData()[1].keep == true)

    -- The bed
    player = start("Gentle")
    local mx, my = player:mapCenter()
    mx, my = math.floor(mx) + 30, math.floor(my) + 20
    for x = mx - 1, mx + 2 do
        for y = my - 1, my + 3 do map:set(x, y, nil) end
        map:set(x, my - 1, map:newBlock("Stone", x, my - 1))
    end
    local bed = map:newBlock("Bed", mx, my)
    map:set(mx, my, bed)
    bed:placeParts()
    map:get(mx + 1, my):interact(player)
    dieAndReturn(player)
    local bx, by, bw, bh = bed:box()
    check("back at the bed", math.abs(player.body:getX() - bx - bw / 2) < 2 and math.abs(player.body:getY() + PLAYER_HEIGHT / 2 - by - bh) < 4)
    local vitals
    player:die()
    vitals = StateSync.vitalsOf(player)
    check("a joined computer hears where", vitals.returnAt and math.abs(vitals.returnAt.x - bx - bw / 2) < 2 and vitals.bed.x == mx)
    player:respawn()
    map:set(mx, my + 1, map:newBlock("Stone", mx, my + 1))
    check("not into a wall", player:returnPoint() == player.spawnX)
    map:set(mx, my + 1, nil)
    bed:destroy()
    check("a broken bed sends it to the start", player:returnPoint() == player.spawnX)

    -- Hardcore, in a throwaway world with a joined player
    player = start("Hardcore")
    saveScene(world)
    currentWorld = world
    local friend = Players.add(player:new(0, 0, "Friend"), false)
    savePlayerTo(world, friend)
    local friendFolder, ownFolder = playerFolder(world, friend), playerFolder(world, player)
    friend:die()
    check("hardcore: a friend loses only their own character", friend.lost and love.filesystem.getInfo(friendFolder) == nil
        and hasSave(world) and love.filesystem.getInfo(ownFolder) ~= nil and currentWorld == world)
    saveScene(world)
    savePlayerTo(world, friend)
    check("and it isnt saved again", love.filesystem.getInfo(friendFolder) == nil)
    for i = 1, 40 do friend:update(RESPAWN_TIME / 30) end
    check("nor back", friend:isDead())
    player:die()
    check("hardcore: the owner's death takes the world", not hasSave(world) and love.filesystem.getInfo(SAVE_FOLDER .. "/" .. world) == nil and currentWorld == nil)
    if hasSave(world) then deleteWorld(world) end

    local Server = require "network.server"
    check("a server's rule", Server.parse("death = Hard").death == "Hard" and Server.parse("death = Odd").death == DEFAULT_DEATH)
    currentWorld = keptWorld
    initVars()
end


function Tests.goals()
    section = "first steps"
    -- The goals a new player follows(see ui/goals), played in order from an empty bag
    local Goals = require "ui.goals"
    local Players = require "entities.players"
    local Inventories = require "items.inventories"
    local Tools = require "items.tools"
    local Knowledge = require "magic.knowledge"
    local Spell = require "magic.spell"
    local SpellEditor = require "ui.spellEditor"
    local desert = nil      -- A start with no trees around
    for try = 1, 200 do
        initVars()
        map.seed = try      -- An older world, a new one never starts there
        local away = Goals.toTrees(Players.localPlayer)
        if away ~= 0 then
            desert = Goals.list[1].step(Players.localPlayer)
            check("on the side it says", desert:find(away < 0 and "left" or "right") ~= nil)
            Players.localPlayer.body:setX(Players.localPlayer.body:getX() + away * TILE_SIZE)
            check("and they grow there", Goals.toTrees(Players.localPlayer) == 0)
            break
        end
    end
    check("a desert start points to the trees", desert ~= nil and desert:find("Head ") ~= nil, tostring(desert))
    local dry = 0
    for world = 1, 60 do
        initVars()
        -- The ground itself, a desert's is sand
        local mx, my = Players.localPlayer:mapCenter()
        mx, my = math.floor(mx), math.floor(my) + 60
        while my > 1 and (map:get(mx, my) == nil or map:get(mx, my).species ~= nil) do my = my - 1 end
        dry = dry + ((Goals.toTrees(Players.localPlayer) ~= 0 or map:get(mx, my).name:find("Sand")) and 1 or 0)
    end
    check("a new world starts where wood grows", dry == 0, dry .. " of 60 didnt")
    local player = Players.localPlayer
    local bag = player.inventory
    local function give(name, count) Inventories.add(bag, name, count or 1) end
    local function at() local goal = Goals.next(player) return goal and goal.name end
    local function step() return Goals.next(player).step(player) end
    local mx, my = player:mapCenter()
    mx, my = math.floor(mx), math.floor(my)
    local function put(name, dx) map:set(mx + dx, my, map:newBlock(name, mx + dx, my)) end

    check("it starts with a tree", at() == "wood")
    give("OakWood", 4)
    local text, have, need = step()
    check("and counts the wood", have == 4 and need == 10, tostring(have))
    give("OakWood", 6)
    check("then the station", at() == "station" and step():find("Crafting") ~= nil, step())
    Inventories.remove(bag, "OakWood", 10)
    check("spending the wood doesnt go back", at() == "station")
    text, have, need = step()
    check("it says what is missing", have == 0 and need == 10 and text:find("wood") ~= nil, text)
    give("WoodworkingStation")
    check("a station in the bag is to be placed", step():find("right mouse") ~= nil, step())
    put("WoodworkingStation", 1)
    check("then the table", at() == "table")
    put("ArcaneTable", 2)
    check("then the parts", at() == "parts")
    give("OakRod")
    check("one by one", step():find("core") ~= nil, step())
    give("WoodenCore") give("WoodenMote")
    check("then the wand", at() == "wand" and step():find("Arcane Table") ~= nil)
    local wand = Tools.build("Wand", {"OakRod", "WoodenCore", "WoodenMote"})
    Inventories.addStack(bag, wand)
    check("a wand in the bag is to be held", step():find("Shift") ~= nil, step())
    player.equipment.mainHand = wand
    check("then torches", at() == "torches")
    give("Torch")
    check("then the forge", at() == "forge")
    local forge = map:newBlock("Forge", mx - 1, my)
    map:set(mx - 1, my, forge)
    check("then copper", at() == "copper")
    text, have, need = step()
    check("ore first", text:find("ore") ~= nil and need == 12, text)
    give("CopperOre", 12)
    check("then the forge smelts it", step():find("Put the ore") ~= nil, step())
    forge.input, forge.fuel = {item = "CopperOre", count = 12}, false
    check("which needs wood", step():find("wood") ~= nil, step())
    forge.input, forge.output = false, {item = "CopperBar", count = 4}
    check("and holds the bars", step():find("Take the bars") ~= nil, step())
    give("CopperCore")
    check("the core is swapped at the table", step():find("comes apart") ~= nil, step())
    player.equipment.mainHand = Tools.build("Wand", {"OakRod", "CopperCore", "WoodenMote"})
    check("then a spell", at() == "spell")
    text, have, need = step()
    check("which takes ink", have == 0 and need == 2 and text:find("Slime") ~= nil, text)

    -- The editor walks through it
    check("nothing is taught without ink", not Goals.teachesSpell(player))
    give("SlimeInk")
    local shown = Goals.shown
    Goals.shown = true
    local editor = SpellEditor:new(player.spellbook)
    local function spot() local _, where = editor:lesson() return where end
    check("a spell of your own first", spot() == "new")
    editor.lessonSpell = true
    check("then a slot", spot() == "slot")
    editor.target = {spell = editor.spell, slot = 1, depth = 1}
    check("then the rune", spot() == "rune")
    editor.guide = "Damage"
    check("then drawing it", spot() == "pad")
    -- Drawn exactly over its lines
    for i, stroke in ipairs(require("magic.strokes").fromGlyph(RUNE_REGISTRY.Damage.glyph)) do
        local points = {}
        for j, point in ipairs(stroke) do points[j] = {point[1] * 0.7, point[2] * 0.7} end
        table.insert(editor.strokes, points)
        editor:recognizeDrawing()
        if i == 1 then
            check("not after half the rune", spot() == "pad", tostring(spot()))
        end
    end
    check("then placing it", spot() == "place", tostring(spot()))
    editor:place(editor.target, "Damage", {quality = 1, strokes = {}})
    editor:clearDrawing()
    check("then writing it", spot() == "write")
    editor:scribe("SlimeInk")
    check("then it is done", editor.wrote and spot() == nil and editor:lesson() ~= nil)
    check("that is the last goal", at() == nil, tostring(at()))
    check("it isnt taught again", not SpellEditor:new(player.spellbook).taught)
    check("what is done is kept", Knowledge.fromData(player.knowledge).goals.spell == true)

    -- Any order: someone who holds a copper wand is past everything before it
    initVars()
    player = Players.localPlayer
    player.equipment.mainHand = Tools.build("Wand", {"OakRod", "IronCore", "WoodenMote"})
    check("a better wand skips to the spell", at() == "spell", tostring(at()))
    Goals.shown = shown
end


function Tests.music()
    section = "music"
    -- Which piece plays where(see world_utils/music). Nothing is played in a test
    local Music = require "world_utils.music"
    local Sound = require "world_utils.sound"
    local WorldClock = require "world_utils.worldClock"
    local Biomes = require "world_utils.biomes"
    local Generator = require "world_utils.generator"
    initVars()
    local missing = {}
    local function need(name) if Sound.path("music/" .. name) == nil then table.insert(missing, name) end end
    for i, name in ipairs({"title", "day", "dusk", "night", "nightLit", "caves", "boss"}) do need(name) end
    for name, biome in pairs(BIOME_REGISTRY) do if biome.music ~= nil then need(biome.music) end end
    check("every piece has a file", #missing == 0, table.concat(missing, ", "))

    local state, player = game_state, require("entities.players").localPlayer
    game_state = MENU_STATE
    check("the menu has the title's", Music.pick() == "title", Music.pick())
    game_state = IN_WORLD_STATE
    local function stand(tx, depth) player.body:setPosition(tx * TILE_SIZE, (Generator.surfaceRow(tx, map.seed, map.settings) + depth) * TILE_SIZE) end
    map.time = WorldClock.dayLength() * 0.5
    for tx = 0, 4000, 25 do
        local biome = Biomes.surface(tx, map.seed, map.settings)
        if not missing[biome.name] then
            missing[biome.name] = true
            stand(tx, -2)
            check(biome.name .. " by day", Music.pick() == (biome.music or "day"), Music.pick())
        end
    end
    map.time = 0
    check("night everywhere", Music.pick() == "night", Music.pick())
    map.time = WorldClock.dayLength() * 0.76
    check("from the evening on", Music.pick() == "night", Music.pick())
    map.time = WorldClock.dayLength() * 0.24
    check("but not in the morning", Music.pick() ~= "night", Music.pick())
    map.time = 0
    stand(0, UNDERGROUND_DEPTH + 2)
    check("caves under it, day or night", Music.pick() == "caves", Music.pick())
    stand(0, DEEP_DEPTH + 2)
    check("the deep has its own", Music.pick() == "deep", Music.pick())
    local x, y = player.body:getWorldCenter()
    local lord = ENTITY_REGISTRY.KnightLord:new(x + 10 * TILE_SIZE, y)
    table.insert(map.enemies.enemies, lord)
    check("a boss near has the fight's", Music.pick() == "boss", Music.pick())
    lord.body:setPosition(x + 80 * TILE_SIZE, y)
    check("not one far away", Music.pick() == "deep", Music.pick())
    table.remove(map.enemies.enemies)
    lord:destroy()

    -- The night is warm in the light, by how bright it is
    check("dark in the dark, and under the moon", Music.warmthAt(0.1, 0.1, 0.2) == 0 and Music.warmthAt(unpack(AMBIENT_LIGHT.night)) == 0)
    check("warm by a torch", Music.warmthAt(1, 0.7, 0.4) == 1)
    local near, far = Music.warmthAt(0.7, 0.45, 0.3), Music.warmthAt(0.6, 0.4, 0.25)
    check("and between them on the way", near > far and far > 0 and near < 1, near .. " " .. far)

    -- It waits until the player has settled, a fight and the menu dont
    Music.follow("title", 1)
    Music.follow("day", 0.1)
    check("the world's starts at once after the menu", Music.playing == "day", Music.playing)
    Music.follow("caves", 1)
    Music.follow("day", 1)
    Music.follow("caves", 3.5)
    check("a short visit changes nothing", Music.playing == "day", Music.playing)
    Music.follow("caves", 1)
    check("staying does", Music.playing == "caves", Music.playing)
    Music.rest()
    Music.follow("caves", 1)
    check("then a while of quiet", Music.playing == nil)
    Music.follow("boss", 0.1)
    check("which a fight ends", Music.playing == "boss", Music.playing)
    Music.follow("caves", 0.1)
    Music.rest()
    Music.follow("caves", 100)
    check("or time", Music.playing == "caves", Music.playing)

    -- The day ends in dusk, the night comes straight away for whoever climbs out into it
    Music.follow("night", 5, true)
    check("out of a cave it is night", Music.playing == "night", Music.playing)
    Music.follow("snow", 5, true)
    Music.follow("night", 5, true)
    check("a day on the surface goes through dusk", Music.playing == "dusk", Music.playing)
    Music.follow("night", 30, true)
    check("which plays to its end", Music.playing == "dusk", Music.playing)
    Music.fallNight()
    Music.follow("night", 1, true)
    check("then the night", Music.playing == "night", Music.playing)
    game_state = state
end


function Tests.footsteps()
    section = "footsteps"
    -- Steps by how far a creature walks and what it walks on(see world_utils/footsteps)
    local Sound = require "world_utils.sound"
    local Players = require "entities.players"
    local Footsteps = require "world_utils.footsteps"
    initVars()
    local player = Players.localPlayer
    local near, heard = Sound.near, {}
    Sound.near = function(name, _, _, options) table.insert(heard, {name = name, volume = options.volume}) end
    local mx, my = player:mapCenter()
    mx, my = math.floor(mx), math.floor(my)
    local function floor(name)
        -- A room with a floor of one block
        for x = mx - 8, mx + 8 do
            for y = my - 5, my + 2 do
                map:set(x, y, nil)
            end
            local tx, ty = map:mapToTile(x, my + 1)
            map:set(x, my + 1, BLOCK_REGISTRY[name]:new(tx * TILE_SIZE, ty * TILE_SIZE, TILE_SIZE, TILE_SIZE))
        end
    end
    local function stand(who, tiles, up)
        -- On the floor so many tiles from the middle
        local tx, ty = map:mapToTile(mx, my + 1)
        who.body:setPosition((tx + 0.5 + tiles) * TILE_SIZE, (ty - (up or 0)) * TILE_SIZE - who.height / 2)
    end
    local function walk(who, from, to, name)
        -- The names heard over a walk
        if name ~= nil then floor(name) end
        heard = {}
        stand(who, from)
        for i = 1, 20 do Footsteps.follow(who, 1 / 60) end
        for i = 1, 100 do
            stand(who, from + (to - from) * i / 100)
            Footsteps.follow(who, 1 / 60)
        end
        return #heard, heard[1] and heard[1].name or "nothing"
    end
    local count, name = walk(player, -3, 3, "Grass")
    check("a step for every so far", count == 4, count)      -- A short one, then three
    for block, ground in pairs({Grass = "Grass", Dirt = "Dirt", Sand = "Sand", Snow = "Snow", Mud = "Mud", Stone = "Stone", Planks = "Wood", Platform = "Wood", LairIce = "Stone"}) do
        count, name = walk(player, -3, 3, block)
        check(block .. " sounds like " .. ground, name:match("^step(%a+)%d$") == ground, name)
        check("each step has a file", Sound.path(name) ~= nil, name)
    end
    local twice = false
    for i = 2, #heard do twice = twice or heard[i].name == heard[i - 1].name end
    check("never the same one twice in a row", not twice)
    walk(player, 0, 0)
    check("standing still is silent", #heard == 0, #heard)
    for i = 1, 200 do stand(player, (i % 2) * 0.1) Footsteps.follow(player, 1 / 60) end
    check("trembling in place is silent", #heard == 0, #heard)
    -- In the air, and coming down
    for i = 0, 60 do stand(player, i / 20, 3) Footsteps.follow(player, 1 / 60) end
    check("no steps in the air", #heard == 0, #heard)
    for i = 9, 0, -1 do stand(player, 3, i / 3) Footsteps.follow(player, 1 / 60) end
    check("a landing is heard, louder than a step", #heard == 1 and heard[1].volume > 0.4, #heard)
    stand(player, 3, 0.5) Footsteps.follow(player, 1 / 60) stand(player, 3) Footsteps.follow(player, 1 / 60)
    check("a small drop isnt", #heard == 1, #heard)
    stand(player, -4) Footsteps.follow(player, 1 / 60)
    check("being put somewhere else is no step", #heard == 1, #heard)
    -- Who has them
    local tx, ty = player.body:getWorldCenter()
    local function voice(class)
        local who = ENTITY_REGISTRY[class]:new(tx, ty)
        local steps = walk(who, -3, 3)
        local volume = heard[1] and heard[1].volume or 0
        who:destroy()
        return steps, volume
    end
    stand(player, 0)
    local zombie, soft = voice("Zombie")
    local knight, loud = voice("ShieldKnight")
    check("zombies and knights step, a knight harder", zombie > 0 and knight > 0 and loud > soft, zombie .. " " .. knight)
    check("beetles patter", (voice("Beetle")) > zombie)
    check("bats and slimes dont", (voice("Bat")) == 0 and (voice("Slime")) == 0)
    Sound.near = near
end


function Tests.sounds()
    section = "sounds"
    -- What is heard, by whom and how loud(see world_utils/sound). Nothing is played in a test
    local Sound = require "world_utils.sound"
    local Players = require "entities.players"
    local SpellSync = require "network.spellSync"
    initVars()
    local player = Players.localPlayer
    local x, y = player.body:getWorldCenter()
    local level, pan = Sound.heard(x, y)
    check("close by is loud and in the middle", level == 1 and math.abs(pan) < 0.01)
    local far, side = Sound.heard(x + 20 * TILE_SIZE, y)
    check("farther is quieter, from its side", far > 0 and far < 0.5 and side > 0.5, far)
    check("too far is silent, thunder carries", Sound.heard(x - 40 * TILE_SIZE, y) == 0 and Sound.heard(x - 40 * TILE_SIZE, y, 3) > 0)

    -- Every sound the game asks for by a fixed name has its file, and so has every block, creature and element
    local missing = {}
    local function need(name) if Sound.path(name) == nil then table.insert(missing, name) end end
    for _, name in ipairs({"click", "open", "pickup", "craft", "levelUp", "learn", "place", "castBullet", "castLaser", "castArea",
        "castSelf", "castBlock", "castTrap", "laser", "hit", "hitFire", "hitFrost", "hitPoison", "hitLightning", "slam", "zap",
        "thunder", "steam", "jump", "block", "slimeHop", "bow", "swing", "bossWake", "bossCast", "gate", "rain",
        "golemBreath", "stormGather", "phoenixScreech", "phoenixSwoop", "phoenixIce", "phoenixGale", "toadLeap", "toadLand", "toadTongue", "toadBite", "toadFire", "toadPop", "toadGulp", "toadSink", "toadBurst", "lordStep", "lordSwing", "lordHit", "unicornWhinny", "unicornScrape", "unicornHoof", "unicornGallop"}) do need(name) end
    for name, class in pairs(BLOCK_REGISTRY) do need("break" .. tostring(class.sound)) end
    for name, class in pairs(ENTITY_REGISTRY) do
        if class.voice ~= nil then need(class.voice .. "Hurt") need(class.voice .. "Die") end
    end
    check("every sound has a file", #missing == 0, table.concat(missing, ", "))
    check("an unknown sound has none", Sound.path("nothingLikeIt") == nil)
    check("wood sounds like wood", BLOCK_REGISTRY.OakLog.sound == "Wood" and BLOCK_REGISTRY.Dirt.sound == "Dirt" and BLOCK_REGISTRY.CopperOre.sound == "Stone")

    -- Every boss has its own sound before an attack and for what it fires, on a joined computer too
    local Spell = require "magic.spell"
    local Boss = require "entities.boss"
    local near, heard = Sound.near, {}
    local tells = {}
    for name, class in pairs(ENTITY_REGISTRY) do
        if class.boss then
            local boss = class:new(x, y)
            check(name .. " has a tell of its own", boss.tellSound ~= Boss.tellSound and tells[boss.tellSound] == nil and Sound.path(boss.tellSound) ~= nil, boss.tellSound)
            tells[boss.tellSound] = true
            local fires = 0
            for key, value in pairs(boss) do
                if type(value) == "table" and value.castSound ~= nil then
                    fires = fires + 1
                    check(name .. " " .. key .. " has a file", Sound.path(value.castSound) ~= nil, value.castSound)
                    Sound.near = function(sound) table.insert(heard, sound) end
                    spells:addCircle(value, x, y, 1, 0)
                    Sound.near = near
                    check(name .. " " .. key .. " sounds like it", heard[#heard] == value.castSound, heard[#heard])
                end
            end
            check(name .. " fires with a sound of its own", fires > 0 or name == "MarshToad")       -- It casts nothing, its moves are in the list above
            boss:destroy()
        end
    end
    -- Steps keep their time however long the frames are, and start at once after standing still
    local walker, steps, at = ENTITY_REGISTRY.KnightLord:new(x, y), 0, Sound.at
    Sound.at = function(name) steps = steps + (name == "lordStep" and 1 or 0) end
    local clock = spells.time
    for i = 1, 60 do
        spells.time = clock + i / 60
        walker:footsteps(1 / 60, "lordStep", 0.45)
    end
    check("a step at once, then one every 0.45 seconds", steps == 3, steps)
    spells.time = spells.time + 5
    walker:footsteps(1 / 60, "lordStep", 0.45)
    check("and at once after standing still", steps == 4, steps)
    Sound.at, spells.time = at, clock
    walker:destroy()
    local sent = require("libraries.binser.binser").serialize(Spell:new("Bullet", {"Fire"}):toData())
    local function told2(sound)
        heard = {}
        Sound.near = function(name) table.insert(heard, name) end
        SpellSync.applyCasts({casts = {{id = 987654, version = 1, data = sent, x = x, y = y, dirX = 1, dirY = 0, sound = sound}}})
        Sound.near = near
        return heard[1]
    end
    check("a joined player hears the boss's own sound", told2("golemFire") == "golemFire", heard[1])
    check("a player's spell keeps its form's", told2(nil) == "castBullet", heard[1])
    check("never a path", told2("../secret") == "castBullet", heard[1])
    SpellSync.reset()

    -- What the others are told
    local told, kept = {}, Sound.onPlay
    Sound.onPlay = function(name, sx, sy, options, who) table.insert(told, {name, sx, who}) end
    local zombie = ENTITY_REGISTRY.Zombie:new(x + 100, y)
    zombie:damage(1)
    zombie:damage(1)
    check("a creature cries once for quick hits", #told == 1 and told[1][1] == "enemyHurt", #told)
    zombie:damage(1e6)
    check("and always when it dies", #told == 2 and told[2][1] == "enemyDie")
    told = {}
    local other = Players.add(require("entities.player"):new(x, y, "Bo"), false)
    Sound.to(other, "levelUp")
    Sound.to(player, "levelUp")
    check("only the one who levelled is told", #told == 1 and told[1][3] == other)
    Sound.near("hit", x, y)
    check("what every computer shows isnt told", #told == 1)
    Sound.onPlay = kept
    local fine = pcall(SpellSync.applySounds, {list = {{n = "../secret", x = 1, y = 1}, {n = 5}, {n = "hit", x = "a"}, {n = "hit", x = 1, y = 2, v = "x"}}})
    check("odd sounds from the network are harmless", fine)

    -- Quiet in the background unless told otherwise, and both settings are kept
    local focus, volume, mute = love.window.hasFocus, Sound.volume, Sound.muteUnfocused
    local write, read, saved = writeData, readData, nil
    writeData = function(path, data) saved = data end
    readData = function() return saved end
    love.window.hasFocus = function() return false end
    check("quiet in the background by default", mute == true and Sound.muted())
    Sound.setMuteUnfocused(false)
    check("unless that is turned off", not Sound.muted())
    Sound.muteUnfocused = true
    Sound.loadSettings()
    check("the choice is remembered with the volume", Sound.muteUnfocused == false and Sound.volume == volume)
    saved = {volume = 0.3}
    Sound.muteUnfocused = true
    Sound.loadSettings()
    check("a setting that isnt there keeps the default", Sound.muteUnfocused == true and Sound.volume == 0.3)
    love.window.hasFocus = function() return true end
    check("never quiet in front", not Sound.muted())
    love.window.hasFocus, writeData, readData = focus, write, read
    Sound.volume, Sound.muteUnfocused = volume, mute

    -- Loops follow their loudness and stop on their own
    for i = 1, 60 do Sound.loop("rain", 0.8) Sound.update(1 / 60) end
    check("rain comes up", Sound.loopLevel("rain") > 0.7, Sound.loopLevel("rain"))
    for i = 1, 120 do Sound.update(1 / 60) end
    check("and fades when it isnt asked for", Sound.loopLevel("rain") < 0.05, Sound.loopLevel("rain"))

    -- Rain is heard where it falls as rain, not in the snow and not deep down
    local Weather, Generator, Biomes = require "world_utils.weather", require "world_utils.generator", require "world_utils.biomes"
    local function rainAt(falls, depth)
        for tx = 0, 6000, 40 do
            local biome, _, share = Biomes.surface(tx, map.seed, map.settings)
            if (biome.precipitation or "rain") == falls and share == 1 then
                player.body:setPosition((tx + 0.5) * TILE_SIZE, (Generator.surfaceRow(tx, map.seed, map.settings) + depth) * TILE_SIZE)
                for i = 1, 90 do Weather.rainSound() Sound.update(1 / 60) end
                return Sound.loopLevel("rain")
            end
        end
    end
    map.forcedWeather = "rain"
    check("rain is heard on the ground", (rainAt("rain", -1) or 0) > 0.8)
    check("not in the snow", (rainAt("snow", -1) or 0) < 0.05)
    check("not deep underground", (rainAt("rain", 40) or 1) < 0.05)
    initVars()
end


function Tests.portForward()
    section = "port forwarding"
    -- Asking the router to open the port(see network/upnp): what is read from routers and what the host is told. No
    -- router is asked anything here, the requests themselves can only be tried on a real one
    local Upnp = require "network.upnp"
    local PortForward = require "network.portForward"
    check("home addresses arent on the internet", Upnp.isPrivate("192.168.1.1") and Upnp.isPrivate("10.0.0.1")
        and Upnp.isPrivate("172.16.0.1") and Upnp.isPrivate("100.64.0.1"))
    check("internet addresses are", not Upnp.isPrivate("203.0.113.5") and not Upnp.isPrivate("172.32.0.1")
        and not Upnp.isPrivate("100.128.0.1"))
    check("a name isnt a home address", not Upnp.isPrivate("router.example"))

    local answer = "HTTP/1.1 200 OK\r\nST: x\r\nLocation: http://192.168.1.1:5000/root.xml\r\n\r\n"
    check("the router says where its description is", Upnp.location(answer, "192.168.1.1") == "http://192.168.1.1:5000/root.xml")
    check("a description somewhere else is ignored", Upnp.location(answer, "192.168.1.9") == nil)
    check("so is one on the internet", Upnp.location("HTTP/1.1 200 OK\r\nLOCATION: http://203.0.113.5/a\r\n", "203.0.113.5") == nil)

    local function described(control)
        return "<root><serviceList><service><serviceType>urn:schemas-upnp-org:service:Layer3Forwarding:1</serviceType>"
            .. "<controlURL>/l3</controlURL></service><service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1"
            .. "</serviceType><controlURL>" .. control .. "</controlURL></service></serviceList></root>"
    end
    local found = Upnp.services(described("/ctl/ip"), "http://192.168.1.1:5000/root.xml")
    check("only the forwarding service is used", #found == 1 and found[1].control == "http://192.168.1.1:5000/ctl/ip")
    check("a service on another computer isnt used", #Upnp.services(described("http://203.0.113.5/ctl"), "http://192.168.1.1:5000/root.xml") == 0)

    local message = Upnp.message({type = "urn:x"}, "AddPortMapping", {{"NewProtocol", "UDP"}, {"NewPortMappingDescription", "a<b"}})
    check("a request holds its fields, made safe", Upnp.value(message, "NewProtocol") == "UDP"
        and message:find("a&lt;b", 1, true) ~= nil and Upnp.value(message, "NewPortMappingDescription") == "a<b")
    check("a tag with a type is read", Upnp.value('<errorCode dt="ui4">725</errorCode>', "errorCode") == "725")
    check("a missing tag is nil", Upnp.value("<a>1</a>", "b") == nil and Upnp.value(nil, "b") == nil)

    local text, lines = PortForward.describe({ok = true, port = 22122, address = "203.0.113.5"})
    check("the player list shows the address", lines[1]:find("203.0.113.5", 1, true) ~= nil)
    check("the chat doesnt", text:find("203.0.113.5", 1, true) == nil)
    text, lines = PortForward.describe({ok = false, port = 22122, reason = "rule", address = "203.0.113.5"})
    check("a rule made on the router may already work", text:find("friends can join if", 1, true) ~= nil
        and lines[2]:find("203.0.113.5", 1, true) ~= nil and text:find("203.0.113.5", 1, true) == nil)
    for i, reason in ipairs({"none", "refused", "taken", "shared"}) do
        text = PortForward.describe({ok = false, port = 22122, reason = reason, by = "192.168.1.7"})
        check("a closed port says why: " .. reason, text:find("not open", 1, true) ~= nil and #text > 45)
    end
end


function Tests.server()
    section = "server"
    -- A dedicated server's settings and console(see network/server)
    local Server = require "network.server"
    local s = Server.parse("")
    check("no server.txt gives the defaults", s.world == "Server world" and s.port == DEFAULT_PORT and s.friendlyFire == false)
    s = Server.parse("world = Big Cave\nport = 23000\nplayers = 99\n# port = 1\nfriendlyFire = true\nname=\nodd = 3")
    check("settings are read", s.world == "Big Cave" and s.port == 23000 and s.friendlyFire == true)
    check("players stay in range", s.players == MAX_PLAYERS)
    check("a server opens its port unless told not to", s.openPort == true and Server.parse("openPort = false").openPort == false)
    check("an empty or unknown setting keeps the default", s.name == "Server" and s.odd == nil)
    check("a broken number keeps the default", Server.parse("port = lots").port == DEFAULT_PORT)
    check("an unknown command lists the commands", (Server.command("dance") or ""):find("kick") ~= nil)
    check("kicking nobody says so", (Server.command("kick Nobody") or ""):find("Nobody named") ~= nil)
    check("kick needs a name", Server.command("kick") == "kick who?")
end


function Tests.marsh()
    section = "marsh"
    -- The marsh(see biomes/marsh): pools of bog that slow, fireflies at night, its own rain
    local Biomes = require "world_utils.biomes"
    local Generator = require "world_utils.generator"
    local Weather = require "world_utils.weather"
    local WorldClock = require "world_utils.worldClock"
    local Players = require "entities.players"
    local new = {biomeWidth = 200, dayLength = DAY_LENGTH}
    local seed = 4242

    local newMarsh = 0
    for cell = -150, 150 do
        newMarsh = newMarsh + (Biomes.surface(cell * 200 + 100, seed, new).name == "Marsh" and 1 or 0)
    end
    check("new worlds have marshes", newMarsh > 30 and newMarsh < 150, newMarsh)

    -- Its ground: every bog tile is held in by ground or more bog, nothing grows on it
    local counts, open, onBog = {}, 0, 0
    for cell = -40, 40 do
        local tx0 = cell * 200 + 60
        if Biomes.surface(tx0, seed, new).name == "Marsh" and Biomes.surface(tx0 + 80, seed, new).name == "Marsh" then
            for tx = tx0, tx0 + 80 do
                local surface = Generator.surfaceRow(tx, seed, new)
                for ty = surface - 10, surface + 2 do
                    local name = Generator.tile(tx, ty, seed, 1000, new)
                    if name ~= nil then counts[name] = (counts[name] or 0) + 1 end
                    if name == "Bog" or name == "DeepBog" then
                        if Generator.tile(tx - 1, ty, seed, 1000, new) == nil or Generator.tile(tx + 1, ty, seed, 1000, new) == nil
                            or Generator.tile(tx, ty + 1, seed, 1000, new) == nil then
                            open = open + 1
                        end
                    end
                end
                if Generator.tile(tx, surface, seed, 1000, new) == "Bog" then
                    local above = Generator.tile(tx, surface - 1, seed, 1000, new)
                    onBog = onBog + ((above == "Reeds" or above == "FireflyReeds" or above == "WillowLog") and 1 or 0)
                end
            end
        end
    end
    for i, name in ipairs({"Bog", "DeepBog", "MossyMud", "Mud", "WillowLog", "WillowLeaves", "WillowVines", "Reeds", "FireflyReeds"}) do
        check("the marsh has " .. name, (counts[name] or 0) > 0 and BLOCK_REGISTRY[name] ~= nil, counts[name])
    end
    check("bog never hangs open", open == 0, open)
    check("nothing grows on bog", onBog == 0, onBog)
    local share = (counts.Bog or 0) / math.max(1, (counts.Bog or 0) + (counts.MossyMud or 0))
    check("part of the ground is bog", share > 0.15 and share < 0.55, share)

    -- Wading in it
    local who = Players.localPlayer
    local bx, by = who.body:getWorldCenter()
    local feet = by + who.height / 2 - 2
    local mx, my = loveToMap(math.floor(bx / TILE_SIZE) * TILE_SIZE, math.floor(feet / TILE_SIZE) * TILE_SIZE)
    local kept = map:get(mx, my)
    map:set(mx, my, nil)
    who:updateMire()
    who.combatStats = require("components.stats.combatStats")(who)
    local speed, jump = who.movement.maxSpeed, who.movement.jumpHeight
    map:set(mx, my, map:newBlock("Bog", mx, my))
    check("bog is walked through", not map:isSolid(mx, my))
    who.statsDirty = false
    who:updateMire()
    check("stepping into bog changes the stats", who.statsDirty == true and who.mire ~= nil)
    who.combatStats = require("components.stats.combatStats")(who)
    check("bog slows", math.abs(who.movement.maxSpeed - speed * BOG_SPEED) < 0.01, who.movement.maxSpeed)
    check("and lowers jumps", math.abs(who.movement.jumpHeight - jump * BOG_JUMP) < 0.01)
    -- A jump goes with the square of its speed, out of the deepest pool with room to spare
    check("a jump still gets out of a pool", JUMP_TILES * BOG_JUMP ^ 2 > 3)
    who.mireProof = true
    who:updateMire()
    check("fliers and bosses dont mind it", who.mire == nil and ENTITY_REGISTRY.Bat.mireProof and ENTITY_REGISTRY.MagmaGolem.mireProof)
    who.mireProof = nil
    map:set(mx, my, nil)
    who:updateMire()
    who.combatStats = require("components.stats.combatStats")(who)
    check("out of it the speed is back", math.abs(who.movement.maxSpeed - speed) < 0.01)

    -- Fireflies: only at night, once
    local time = map.time
    local length = WorldClock.dayLength()
    local day, night = nil, nil
    for i = 0, 99 do
        map.time = i / 100 * length
        if WorldClock.isNight() then night = night or map.time else day = day or map.time end
    end
    local function flies() return require("items.inventories").count(who.inventory, "Firefly") end
    map:set(mx, my, map:newBlock("FireflyReeds", mx, my))
    local had = flies()
    map.time = day
    map:get(mx, my):interact(who)
    check("no fireflies by day", flies() == had and map:get(mx, my).name == "FireflyReeds")
    map.time = night
    map:get(mx, my):interact(who)
    check("a firefly is caught at night", flies() == had + 1 and map:get(mx, my).name == "Reeds", flies())
    require("items.inventories").remove(who.inventory, "Firefly", 1)
    map:set(mx, my, kept)

    -- Its own rain: often, coming and going, only there
    local settings, mapSeed, forced = map.settings, map.seed, map.forcedWeather
    map.settings, map.seed, map.forcedWeather = new, seed, nil
    local wetAt, dryAt
    for cell = -150, 150 do
        local biome, _, inside = Biomes.surface(cell * 200 + 100, seed, new)
        if inside == 1 and biome.name == "Marsh" then wetAt = cell * 200 + 100 end
        if inside == 1 and biome.name == "Plains" then dryAt = cell * 200 + 100 end
    end
    local rain, dry, jumpiest, last = 0, 0, 0, 0
    local step, samples = 1, math.floor(length * 10)
    for t = 0, samples, step do
        map.time = t
        local kind, strength = Weather.at(wetAt)
        rain = rain + (kind ~= nil and 1 or 0)
        dry = dry + (Weather.at(dryAt) ~= nil and 1 or 0)
        if kind ~= "storm" and last ~= nil then jumpiest = math.max(jumpiest, math.abs(strength - last)) end
        last = kind ~= "storm" and strength or nil
    end
    check("it rains a lot more in the marsh", rain > dry * 1.5 and rain / samples > 0.35, rain / samples .. " / " .. dry / samples)
    check("its rain comes and goes slowly", jumpiest <= 1.01 / WEATHER_FADE, jumpiest)
    map.forcedWeather = "clear"
    check("cleared weather clears it too", Weather.at(wetAt) == nil)
    map.settings, map.seed, map.forcedWeather, map.time = settings, mapSeed, forced, time
end


function Tests.perks()
    section = "perks"
    -- Trinkets that change how the player moves, sees and lives(see items/trinkets, Equipments.perks)
    local Equipments = require "items.equipments"
    local Players = require "entities.players"
    local Levels = require "components.stats.levels"
    local Statuses = require "magic.statuses"
    local Building = require "world_utils.building"
    local ManaNetwork = require "world_utils.manaNetwork"
    local OreSight = require "world_utils.oreSight"
    local Spell = require "magic.spell"
    initVars()
    map:emptyMap()
    local player = Players.localPlayer
    local ONE = 1 / 60
    local function wear(first, second)
        player.equipment.trinket1 = first and {item = first, count = 1} or false
        player.equipment.trinket2 = second and {item = second, count = 1} or false
        player.statsDirty = true
        player:update(0)
    end
    local function heal()
        player.hpBar.currentHP, player.manaBar.currentMana = player.hpBar.maxHP, player.manaBar.maxMana
        player.statuses, player.graceUntil = nil, nil
    end

    -- Every trinket can be had: made, in a chest or dropped.
    local sources = {}
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        for j, band in ipairs(def.loot or {}) do
            for k, pool in ipairs(band.pools or {}) do
                for m, e in ipairs(pool) do sources[e[1]] = true end
            end
        end
    end
    local nowhere, plain = {}, {}
    for name, item in pairs(ITEM_REGISTRY) do
        if item.trinket and not sources[name] and #(item.recipes or {}) == 0 then table.insert(nowhere, name) end
        if item.trinket and #(item.effect.text or {}) == 0 then table.insert(plain, name) end
    end
    check("every trinket comes from somewhere", #nowhere == 0, table.concat(nowhere, " "))
    check("every trinket says what it does", #plain == 0, table.concat(plain, " "))

    -- Two effects together
    local both = Equipments.perks(nil, {{airJumps = 1, pushTaken = 0.5, glide = 6, light = {1, 1, 1}}, {airJumps = 1, pushTaken = 0.5, glide = 4}})
    check("perks add up", both.airJumps == 2 and both.pushTaken == 0.25 and both.glide == 4 and both.light[1] == 1)
    wear(nil)
    check("no trinket, no perks", next(player.combatStats.perks) == nil and player:perk("reach", 7) == 7)

    -- High in the air over the spawn
    local px, py = player.body:getPosition()
    local function lift() player.body:setPosition(px, py - 60 * TILE_SIZE) player.body:setLinearVelocity(0, 0) end
    local function press(jump) player.command = {jump = jump, keys = {}} player.grounded = false player:move() local _, vy = player.body:getLinearVelocity() return vy end
    lift()
    player.airJumped, player.jumpHeld = 0, false
    check("no jump in the air without the brace", press(true) == 0)
    wear("WingBrace")
    lift()
    player.airJumped, player.jumpHeld = 0, true
    check("holding jump isnt a second jump", press(true) == 0)
    press(false)
    check("a new press in the air jumps", math.abs(press(true) + player.movement.jumpHeight) < 0.01)
    press(false)
    player.body:setLinearVelocity(0, 0)
    check("only once", press(true) == 0)
    player.grounded = true
    player.command = {keys = {}}
    player:move()
    check("landing gives it back", player.airJumped == 0)

    wear("DriftSeed")
    player.body:setLinearVelocity(0, 15 * TILE_SIZE)
    check("gliding is slow", press(true) == 4 * TILE_SIZE)
    player.body:setLinearVelocity(0, 15 * TILE_SIZE)
    check("without jump it falls", press(false) == 15 * TILE_SIZE)

    -- Pushes, and what a joined player's computer is told(already lowered, it is applied there as it comes)
    wear("AnchorStone")
    local told
    player.movement.pushX = 0
    player.onPush = function(self, vx) told = vx end
    player:push(100, 0)
    check("an anchor takes 30% of a push", math.abs(player.movement.pushX - 30) < 0.01 and math.abs(told - 30) < 0.01, told)
    player.onPush, player.movement.pushX = nil, 0

    -- Bog
    local blockAt = map.blockAt
    map.blockAt = function() return {mire = {speed = 0.5, jump = 0.85}} end
    wear(nil)
    player:updateMire()
    local slow = player.mire ~= nil
    wear("MarshTreads")
    player:updateMire()
    check("bog slows, but not in treads", slow and player.mire == nil)
    map.blockAt = blockAt

    -- Standing still
    wear("StillwaterPendant")
    player.manaBar.currentMana, player.stillFor, player.grounded = 0, 0, true
    player.body:setLinearVelocity(0, 0)
    for i = 1, 30 do player:updateStill(ONE) end
    local early = player.manaBar.currentMana
    for i = 1, 60 do player:updateStill(ONE) end
    check("mana comes faster after a second still", early == 0 and player.manaBar.currentMana > 0)
    player.body:setLinearVelocity(50, 0)
    player:updateStill(ONE)
    check("walking ends it", player.stillFor == 0)

    -- XP
    wear("ScholarsLens")
    player.xp, player.level = 0, 5
    Levels.gain(player, 10)
    check("the lens gives 20% more XP", player.xp == 12, player.xp)

    -- Statuses end in half the time
    local function poisonLasts()
        player.statuses = {poison = {dps = 0.001, stacks = 1, tick = 0, time = 2}}
        local steps = 0
        while player.statuses.poison and steps < 600 do Statuses.update(player, ONE) steps = steps + 1 end
        return steps * ONE
    end
    wear(nil)
    local usual = poisonLasts()
    wear("ClearBell")
    check("poison leaves twice as fast", math.abs(poisonLasts() - usual / 2) < 0.05)

    -- Casting with blood
    wear("BloodQuill")
    heal()
    player.manaBar.currentMana = 5
    local maxHP = player.hpBar.maxHP
    local can = ManaNetwork.available(player)
    check("blood counts as mana", math.abs(can - (5 + maxHP * (1 - BLOOD_CAST_FLOOR) / 0.6)) < 0.01, can)
    ManaNetwork.pay(player, 15)
    check("it pays what the mana doesnt", player.manaBar.currentMana == 0 and math.abs(player.hpBar.currentHP - (maxHP - 6)) < 0.01, player.hpBar.currentHP)
    ManaNetwork.pay(player, ManaNetwork.available(player))
    check("it never takes the last 20%", math.abs(player.hpBar.currentHP - maxHP * BLOOD_CAST_FLOOR) < 0.01)

    -- A killing hit
    wear("UndyingCoal")
    heal()
    player.lastStandAt = nil
    player:damage(1e6, nil, nil, player)
    check("the coal saves the wearer", not player:isDead() and math.abs(player.hpBar.currentHP - maxHP * 0.3) < 0.01)
    player:damage(1e6, nil, nil, player)
    check("and for a moment after", not player:isDead())
    player.graceUntil = nil
    wear(nil)
    wear("UndyingCoal")
    player:damage(1e6, nil, nil, player)
    check("not twice, even taken off and on", player:isDead())
    player:respawn()

    -- Every fifth cast
    wear("Metronome")
    heal()
    player.castsMade = nil
    local paid, realPay = {}, ManaNetwork.pay
    ManaNetwork.pay = function(who, amount) table.insert(paid, amount) end
    local spell = player.spellbook.entries and player.spellbook.entries[1] and player.spellbook.entries[1].spell or Spell:new("Bullet")
    for i = 1, 10 do
        spell.cooldownEnd = nil
        spell:shoot(player, nil, nil, 1, 0)
    end
    ManaNetwork.pay = realPay
    local free = 0
    for i, amount in ipairs(paid) do if amount == 0 then free = free + 1 end end
    check("every fifth spell is free", #paid == 10 and free == 2 and paid[5] == 0 and paid[10] == 0, #paid .. " " .. free)

    -- Building reach
    local bx, by = player.body:getWorldCenter()
    local function tooFar(tiles)
        local target = Building.target(player, bx, by - tiles * TILE_SIZE)     -- Straight up, nothing in the way
        return target ~= nil and target.reason == "Too far"
    end
    player.hotbarSlot = 1
    player.inventory.slots[1] = {item = "Stone", count = 5}
    wear(nil)
    local far = tooFar(8)
    wear("PlumbLine")
    if Building.target(player, bx + TILE_SIZE, by) ~= nil then
        check("a plumb line reaches further", far and not tooFar(8) and tooFar(12))
    else
        check("a plumb line test holds a block", false)
    end

    -- Ores through the rock
    local realPeek = map.peek
    map.peek = function(self, x, y) return (x == 3 and y == 3) and {ore = {color = {1, 0.5, 0}}} or nil, true end
    local cx, cy = map:mapToTile(3, 3)
    local seen = OreSight.look((cx + 2.5) * TILE_SIZE, (cy + 0.5) * TILE_SIZE)
    local none = OreSight.look((cx + 40) * TILE_SIZE, cy * TILE_SIZE)
    check("only ores in range are found", #seen == 1 and #none == 0, #seen .. " " .. #none)
    map.peek = realPeek
    initVars()
end


function Tests.towerGlyphs()
    section = "tower glyphs"
    -- What mage towers teach(see Structures.glyphFor, GlyphWall:runeFor) and a real start, without the testing switches
    local Structures = require "world_utils.structures"
    local Knowledge = require "magic.knowledge"
    local Spellbooks = require "magic.spellbooks"
    local Players = require "entities.players"
    local templated, testingBook = ALL_RUNES_TEMPLATED, TESTING_SPELLBOOK
    ALL_RUNES_TEMPLATED, TESTING_SPELLBOOK = false, false
    initVars()
    map:emptyMap()
    local player = Players.localPlayer
    check("a real start knows three runes", Knowledge.counts(player.knowledge) == #STARTING_RUNES, Knowledge.counts(player.knowledge))
    local usable = #player.spellbook.spells == 2
    for i, entry in ipairs(player.spellbook.spells) do
        usable = usable and entry.spell ~= nil
    end
    check("and two spells", usable, #player.spellbook.spells)

    local boss = Structures.bossRunes()
    local low, high = Structures.towerRunes(STRONG_RUNE_LEVEL - 1), Structures.towerRunes(STRONG_RUNE_LEVEL)
    local clean = true
    for i, name in ipairs(low) do
        clean = clean and (RUNE_REGISTRY[name].towerLevel or 1) < STRONG_RUNE_LEVEL
    end
    for i, name in ipairs(high) do
        clean = clean and not boss[name] and name ~= "Bullet" and name ~= "Damage" and name ~= "Dig"
    end
    check("low towers teach only basic runes, none a boss's", clean and #low >= 5, #low)
    local total = 0
    for name in pairs(RUNE_REGISTRY) do total = total + 1 end
    local bosses = 0
    for name in pairs(boss) do bosses = bosses + 1 end
    check("every rune is learned somewhere", #high + bosses + #STARTING_RUNES == total, #high .. " " .. bosses)

    -- Explorers in many worlds: every tower teaches something new until nothing is left
    local seedKept, wasted, most, sumLevel, sumTowers, worlds = map.seed, 0, 0, 0, 0, 12
    for w = 1, worlds do
        map.seed = w * 7919
        for way = 1, 2 do       -- Only east, or both ways by turns
            local knowledge, left = Knowledge.new(), #high
            local cell, towers, level = 0, 0, 0
            while left > 0 and towers < 60 do
                local at = way == 1 and cell or (cell % 2 == 0 and cell / 2 or -(cell + 1) / 2)
                cell = cell + 1
                local found = Structures.byId("MageTower:" .. at)
                if found then
                    level = Structures.level(found)
                    local name = Structures.glyphFor(at, level, function(n) return Knowledge.knows(knowledge, n) end)
                    if Knowledge.discover(knowledge, name, "") then
                        towers, left = towers + 1, left - 1
                    elseif level >= STRONG_RUNE_LEVEL then
                        wasted = wasted + 1
                    end
                end
                if cell > 400 then break end
            end
            most = math.max(most, left)
            if way == 2 then sumLevel, sumTowers = sumLevel + level, sumTowers + towers end
        end
    end
    map.seed = seedKept
    check("no tower repeats while there is something to learn", wasted == 0, wasted)
    check("towers teach all of theirs", most == 0, most)
    print(string.format("  towers for all %d: %.1f, the last at level %.0f on average", #high, sumTowers / worlds, sumLevel / worlds))

    -- A wall: one rune for each reader, and only one
    local wall = map:newBlock("GlyphWall", 5, 5)
    wall.towerId, wall.towerCell, wall.towerLevel = "MageTower:3", 3, 12
    local realUi = uihandler
    uihandler = {toast = function() end}
    local before = Knowledge.counts(player.knowledge)
    local shown = wall:runeFor(player)
    wall:interact(player)
    local after = Knowledge.counts(player.knowledge)
    wall:interact(player)
    check("a wall teaches the rune it shows, once", after == before + 1 and Knowledge.counts(player.knowledge) == after
        and Knowledge.knows(player.knowledge, shown) and wall:runeFor(player) == shown)
    local other = {knowledge = Knowledge.new()}
    other.knowledge.runes[shown] = Knowledge.DISCOVERED
    check("someone who knows it is shown another", wall:runeFor(other) ~= shown)
    local saved = Knowledge.fromData(player.knowledge)
    check("what a tower taught is saved", saved.read["MageTower:3"] == shown and Knowledge.fromData({}).read ~= nil)
    local again = map:newBlock("GlyphWall", 6, 5)
    again:load({hpBar = again.hpBar, rune = "Fire", towerId = "MageTower:3", towerCell = 3, towerLevel = 12})
    check("the wall keeps its tower through a save", again:runeFor(player) == shown)
    uihandler = realUi
    ALL_RUNES_TEMPLATED, TESTING_SPELLBOOK = templated, testingBook
    initVars()
end


function Tests.guides()
    section = "tracing guides"
    -- Bosses give the tracing guides(see Boss:giveGuides), which never teach a rune by themselves
    local Knowledge = require "magic.knowledge"
    local Boss = require "entities.boss"
    local Players = require "entities.players"
    local templated = ALL_RUNES_TEMPLATED
    ALL_RUNES_TEMPLATED = false
    initVars()
    map:emptyMap()
    local player = Players.localPlayer

    local missing, wrong, shared, giver = {}, {}, {}, {}
    for name in pairs(RUNE_REGISTRY) do
        local start = false
        for i, known in ipairs(STARTING_RUNES) do start = start or known == name end
        if not start and Knowledge.guideFrom(name) == nil then table.insert(missing, name) end
    end
    for key, class in pairs(ENTITY_REGISTRY) do
        for i, name in ipairs(class.guides or {}) do
            if RUNE_REGISTRY[name] == nil then table.insert(wrong, key .. " " .. name) end
            if giver[name] ~= nil then table.insert(shared, name .. "(" .. giver[name] .. ", " .. key .. ")") end
            giver[name] = key
        end
        if class.teaches ~= nil then
            check(key .. " gives the guide of the rune it teaches", (Knowledge.guideFrom(class.teaches) or ""):find(class.displayName) ~= nil)
        end
    end
    check("every rune has a guide somewhere", #missing == 0, table.concat(missing, " "))
    check("no rune's guide is given twice", #shared == 0, table.concat(shared, " "))
    check("every guide is of a real rune", #wrong == 0, table.concat(wrong, " "))

    local k = Knowledge.new()
    check("a guide can come before its rune", Knowledge.unlockGuide(k, "Speed") and not Knowledge.unlockGuide(k, "Speed"))
    check("and doesnt teach it", not Knowledge.knows(k, "Speed") and not Knowledge.isTemplated(k, "Speed"))
    check("finding the rune then makes it traceable", Knowledge.discover(k, "Speed", "") and Knowledge.isTemplated(k, "Speed"))
    Knowledge.discover(k, "Size", "")
    check("a rune without its guide isnt", Knowledge.knows(k, "Size") and not Knowledge.isTemplated(k, "Size"))
    check("guides are saved", Knowledge.isTemplated(Knowledge.fromData(k), "Speed") and Knowledge.fromData({}).guides ~= nil)
    check("the starting runes need none", not Knowledge.unlockGuide(k, "Bullet"))

    -- A real win: everyone in the fight, not who is far away
    local realUi, toasts = uihandler, {}
    uihandler = {toast = function(self, text) table.insert(toasts, text) end}
    local x, y = player.body:getWorldCenter()
    local function other(px)
        return {name = "Bo", knowledge = Knowledge.new(), body = {getWorldCenter = function() return px, y end}}
    end
    local near, far = other(x + TILE_SIZE), other(x + 500 * TILE_SIZE)
    table.insert(Players.all, near)
    table.insert(Players.all, far)
    local boss = setmetatable({displayName = "Golem", guides = {"Fire", "Area"}, altarX = x, altarY = y,
        body = player.body}, {__index = Boss})
    boss:die()
    local second = #toasts
    boss:giveGuides()
    table.remove(Players.all)
    table.remove(Players.all)
    uihandler = realUi
    check("beating a boss gives its guides", player.knowledge.guides.Fire and player.knowledge.guides.Area
        and not Knowledge.knows(player.knowledge, "Fire"))
    check("to everyone in the fight only", near.knowledge.guides.Fire and next(far.knowledge.guides) == nil)
    check("and says so once", second == 2 and #toasts == 2, #toasts)
    ALL_RUNES_TEMPLATED = templated
    initVars()
end


function Tests.reactions()
    section = "reactions"
    -- Element reactions(see magic/reactions), with real enemies and the host player
    local Reactions = require "magic.reactions"
    local Elements = require "magic.elements"
    local Statuses = require "magic.statuses"
    local EnemyCasting = require "magic.enemyCasting"
    local Knowledge = require "magic.knowledge"
    local Players = require "entities.players"
    initVars()
    map:emptyMap()
    local player = Players.localPlayer
    local px, py = player.body:getPosition()
    local high = py - 60 * TILE_SIZE        -- In the open air
    player.body:setPosition(px - 30 * TILE_SIZE, high)
    local function enemy(tiles)
        local e = ENTITY_REGISTRY.Zombie:new(px + tiles * TILE_SIZE, high)
        e.hpBar.maxHP, e.hpBar.currentHP, e.hpBar.regen = 1000, 1000, 0
        e.combatStats = e.combatStats or {}
        e.combatStats.damageReduction, e.combatStats.resistReduction = 0, {}
        e.statsDirty = false
        map.enemies:addEnemy(e)
        return e
    end
    local function clear()
        for i = #map.enemies.enemies, 1, -1 do map.enemies.enemies[i]:destroy() end
        map.enemies.enemies = {}
        Reactions.clear()
        player.statuses, player.reactionWait = nil, nil
        player.hpBar.currentHP = player.hpBar.maxHP
    end
    local function lost(e) return e.hpBar.maxHP - e.hpBar.currentHP end
    local function near(a, b) return math.abs(a - b) < 0.05 end
    -- A hit of a circle with these elements by a caster, its own damage left out
    local function strike(target, elements, circle, caster, damage)
        local powers = {}
        for i, name in ipairs(elements) do powers[name] = 1 end
        Statuses.apply(target, Elements.valuesFor(powers), {player = caster or player, spell = circle or {}, damage = damage or 20})
    end
    local burn, poison = 12, 16     -- A whole plain burn and one stack of poison

    -- A circle holds two elements, the rest stay in it and do nothing
    local SpellEditor = require "ui.spellEditor"
    local function elementsIn(spell)
        local list = Elements.of(spell:getParams())
        return list and table.concat(list, " ") or ""
    end
    local four = Spell:new("Bullet", {"Fire", "Fire", "Poison", "Frost", "Lightning", "Damage"})
    check("the first two elements count", elementsIn(four) == "Fire Poison" and four:isExtraElement(2) and not four:isExtraElement(3) and four:isExtraElement(4), elementsIn(four))
    check("the others cost nothing", four:getParams().complexity == Spell:new("Bullet", {"Fire", "Poison", "Damage"}):getParams().complexity)
    check("a third stays when saved", Spell.fromData(four:toData()):readSlot(Spell.fromData(four:toData()).slots[4]) == "Frost")
    local function problem(spell, slot, rune) return SpellEditor.placeProblem(nil, {spell = spell, slot = slot, depth = 1}, rune) end
    local emptied = Spell:new("Bullet", {false, "Fire", false, "Frost"})
    check("a slot emptied before an element", elementsIn(emptied) == "Fire Frost" and not emptied:isExtraElement(1), elementsIn(emptied))
    local two = Spell:new("Bullet", {"Fire", "Poison", {"OnHit", Spell:new("Area")}})
    check("the editor refuses a third", problem(two, 4, "Frost") ~= nil and problem(two, 4, "Damage") == nil)
    check("but lets one be swapped", problem(two, 2, "Frost") == nil and problem(two, 2, "Fire") ~= nil)
    local _, child = two:readSlot(two.slots[3])
    check("a trigger's circle has its own two", problem(child, 1, "Frost") == nil)

    -- Every pair of elements has one
    local pairsOf = 0
    for i, a in ipairs(Elements.LIST) do
        for j = i + 1, #Elements.LIST do
            for k, r in ipairs(Reactions.LIST) do
                local x, y = r.elements[1], r.elements[2]
                if (x == a.name and y == Elements.LIST[j].name) or (y == a.name and x == Elements.LIST[j].name) then pairsOf = pairsOf + 1 end
            end
        end
    end
    check("every two elements react", pairsOf == 6 and #Reactions.LIST == 6, pairsOf)

    -- Steam, both ways around, and what is used up
    for i, order in ipairs({{"Fire", "Frost"}, {"Frost", "Fire"}}) do
        local e, beside, far = enemy(0), enemy(2), enemy(6)
        strike(e, {order[1]})
        check("one element alone does nothing", lost(e) == 0 and Reactions.cloudCount() == 0)
        strike(e, {order[2]})
        check("steam scalds near it, " .. order[1] .. " first", near(lost(e), burn * STEAM_BURN + 20 * STEAM_HIT) and near(lost(beside), lost(e)) and lost(far) == 0, lost(e))
        check("both elements are used up", e.statuses.burn == nil and e.statuses.frost == nil)
        check("there is a cloud in the way", Reactions.cloudCount() == 1 and Reactions.hides(px - 200, high, px + 200, high)
            and not Reactions.hides(px - 200, high - 400, px + 200, high - 400))
        clear()
    end
    local mage = enemy(0)
    player.body:setPosition(px + 6 * TILE_SIZE, high)
    local before = EnemyCasting.canSee(mage, player)
    Reactions.cloud(px + 3 * TILE_SIZE, high, STEAM_RANGE)
    check("casters cant aim through steam", before and not EnemyCasting.canSee(mage, player))
    Reactions.update(STEAM_TIME + 0.1)
    check("it clears", EnemyCasting.canSee(mage, player))
    player.body:setPosition(px - 30 * TILE_SIZE, high)
    clear()

    -- A circle with two elements doesnt react with itself, two circles do
    local e, circle = enemy(0), {}
    for i = 1, 4 do strike(e, {"Fire", "Frost"}, circle) end
    check("one circle doesnt react with itself", lost(e) == 0 and e.statuses.burn ~= nil and e.statuses.frost ~= nil)
    strike(e, {"Lightning"}, {})
    check("another circle does", lost(e) > 0)
    -- And waits before the next
    local after = lost(e)
    strike(e, {"Fire"}) strike(e, {"Frost"})
    check("not again right away", lost(e) == after)
    e.statuses = nil
    for i = 1, 100 do Statuses.update(e, 1 / 60) end
    strike(e, {"Fire"}) strike(e, {"Frost"})
    check("again after the wait", lost(e) > after)
    clear()

    -- Overload: weaker at its edge, pushes away, spares its caster, half on a player
    e = enemy(0)
    local right = enemy(2)
    right.movement.pushX = 0
    strike(e, {"Fire"}) strike(e, {"Lightning"})
    check("overload blasts", near(lost(e), burn + 20 * OVERLOAD_HIT) and lost(right) > 0 and lost(right) < lost(e), lost(e))
    check("and throws them away from it", right.movement.pushX > 0, right.movement.pushX)
    clear()
    e = enemy(0)
    player.body:setPosition(px + TILE_SIZE, high)
    strike(e, {"Fire"}) strike(e, {"Lightning"})
    check("the caster isnt hurt by their own", player.hpBar.currentHP == player.hpBar.maxHP)
    clear()
    local caster = enemy(3)
    player.statsDirty = true
    player:update(0)
    player.combatStats.resistReduction = {}
    player.shield = nil
    strike(player, {"Poison"}, {}, caster) strike(player, {"Fire"}, {}, caster)
    check("on a player at half strength", near(player.hpBar.maxHP - player.hpBar.currentHP, (poison + burn) * REACTION_ON_PLAYERS), player.hpBar.maxHP - player.hpBar.currentHP)
    check("a player learns what happened to them", player.knowledge.reactions["Blight fire"] == true)
    clear()

    -- Another player next to it: spared, unless the world has friendly fire
    local other = setmetatable({name = "Bo", hpBar = {currentHP = 100, maxHP = 100}}, {__index = function(t, k) return nil end})
    other.body = {getWorldCenter = function() return px + TILE_SIZE, high end, isDestroyed = function() return false end}
    other.isDead = function() return false end
    other.damage = function(self, amount) self.hpBar.currentHP = self.hpBar.currentHP - amount end
    Players.all[#Players.all + 1] = other
    player.body:setPosition(px - 30 * TILE_SIZE, high)
    e = enemy(0)
    strike(e, {"Fire"}) strike(e, {"Lightning"})
    local spared = other.hpBar.currentHP == 100
    local kept = map.settings.friendlyFire
    map.settings.friendlyFire = true
    e = enemy(0)
    strike(e, {"Fire"}) strike(e, {"Lightning"})
    check("friends are spared, not with friendly fire", spared and other.hpBar.currentHP < 100)
    map.settings.friendlyFire = kept
    Players.all[#Players.all] = nil
    clear()

    -- Blight fire: all the poison that was left
    e = enemy(0)
    local poisonCircle = {}
    for i = 1, 3 do strike(e, {"Poison"}, poisonCircle) end
    strike(e, {"Fire"})
    check("blight fire lands the poison and the burn", near(lost(e), poison * 3 + burn) and e.statuses.poison == nil and e.statuses.burn == nil, lost(e))
    clear()

    -- Conduct: only the frosted ones
    e = enemy(0)
    local cold, warm = enemy(4), enemy(3)
    strike(cold, {"Frost"}) strike(e, {"Frost"}) strike(e, {"Lightning"})
    check("conduct strikes the frosted ones", near(lost(e), 20 * CONDUCT_HIT) and near(lost(cold), lost(e)) and lost(warm) == 0, lost(cold))
    clear()

    -- Brittle: with armor, without, and over
    e = enemy(0)
    e.combatStats.damageReduction = 0.4
    strike(e, {"Frost"}) strike(e, {"Poison"})
    check("brittle takes armor and resistance off", near(e:damageReduction(), 0.15) and near(e:damageReduction("Fire"), -0.25), e:damageReduction())
    for i = 1, 60 * (BRITTLE_TIME + 1) do Statuses.update(e, 1 / 60) end
    check("and ends", near(e:damageReduction(), 0.4))
    clear()

    -- Septic arc: alone it keeps its poison
    e = enemy(0)
    for i = 1, 3 do strike(e, {"Poison"}, poisonCircle) end
    strike(e, {"Lightning"})
    check("septic arc needs someone near", e.statuses.poison ~= nil and e.statuses.poison.stacks == 3 and (e.reactionWait or 0) <= 0)
    local next1, next2 = enemy(3), enemy(20)
    strike(e, {"Lightning"})
    check("septic arc passes every stack on", next1.statuses ~= nil and next1.statuses.poison.stacks == 3 and next2.statuses == nil and e.statuses.poison == nil)
    clear()

    -- Killing with one: the kill is the caster's, and nothing breaks after it
    e = enemy(0)
    e.hpBar.currentHP, e.dropLoot = 5, function() end
    local form = {player = player, spell = {}, damage = 20, elementParams = Elements.valuesFor({Lightning = 1})}
    setmetatable(form, {__index = require "forms.form"})
    strike(e, {"Fire"})
    Elements.onHit(form, e, px, high)
    check("a reaction can kill, for its caster", e.dying and e.killedBy == player)
    clear()

    -- A creature saved with statuses on: the circle that left them isnt part of the save
    e = enemy(0)
    strike(e, {"Fire", "Frost"}, Spell:new("Bullet", {"Fire", "Frost"}))
    local copied = plainCopy(e.statuses)
    check("statuses can be saved", copied.burn.dps == 4 and copied.burn.leftBy == nil and copied.burn.setBy == nil)
    clear()

    -- A joiner's screens sending their bag again leaves their spells the same circles, a changed spell is a new one
    local ScreenSync = require "network.screenSync"
    local own = ScreenSync.ownOf(player)
    local first = player.spellbook.spells[1].spell
    ScreenSync.applyOwn(player, own)
    local stayed = player.spellbook.spells[1].spell == first
    own.spellbook.spells[1].name = "Other"
    ScreenSync.applyOwn(player, own)
    check("the same spell stays the same circle for a joiner", stayed and player.spellbook.spells[1].name == "Other")

    -- The grimoire's list is saved
    local again = Knowledge.fromData(player.knowledge)
    check("seen reactions are saved", again.reactions.Overload == true and again.reactions.Nothing == nil and next(Knowledge.fromData({}).reactions) == nil)
    initVars()
end


function Tests.wikiText()
    -- The wiki's hand-written text(tools/wiki/text.js) names things by their name in the game, a renamed one would leave a dead link
    local text = love.filesystem.read("tools/wiki/text.js")
    if text == nil then
        return      -- A build has no tools
    end
    local places = {}
    for _, structure in ipairs(STRUCTURE_REGISTRY) do
        places[structure.name] = structure
    end
    local kinds = {item = ITEM_REGISTRY, creature = ENTITY_REGISTRY, rune = RUNE_REGISTRY, place = places, biome = BIOME_REGISTRY}
    local links, missing = 0, {}
    local function look(kind, name)
        links = links + 1
        for registered, registry in pairs(kinds) do
            if (kind == nil or kind == registered) and registry[name] ~= nil then
                return
            end
        end
        table.insert(missing, name)
    end
    text = text:gsub("^.-window%.WIKI_TEXT", "")        -- Its header explains the links with examples
    for link in text:gmatch("%[%[(.-)%]%]") do
        local kind, name = link:match("^(%w+):(%w+)")
        look(kind, name or link:match("^%w+"))
    end
    for kind, name in text:gmatch('\n%s*"(%w+):(%w+)":') do
        look(kind, name)
    end
    check("every name in the wiki's text exists, missing: " .. table.concat(missing, ", "), links > 40 and #missing == 0)

    -- Its numbers are named too, a constant or a value in a creature's file(see tools/wiki/dump)
    local Dump = require "tools.wiki.dump"
    local gone, silent = {}, {}
    for name in pairs(Dump.numbersIn(text)) do
        if name ~= "DAY_MINUTES" and Dump.number(name) == nil then
            table.insert(gone, name)
        end
    end
    check("every number in the wiki's text exists, missing: " .. table.concat(gone, ", "), #gone == 0)
    check("a number that isnt there is nil", Dump.number("Unicorn.NOTHING") == nil and Dump.number("NOTHING.1") == nil
        and Dump.number("Unicorn.STUN_TIME") ~= nil and Dump.number("SKELETON_RANGE.2") == SKELETON_RANGE[2])
    -- A new creature needs a word on what it does
    for name in pairs(ENTITY_REGISTRY) do
        if not Dump.HIDDEN[name] and not text:find("\n%s+" .. name .. ": `") then
            table.insert(silent, name)
        end
    end
    check("the wiki tells how every creature behaves, missing: " .. table.concat(silent, ", "), #silent == 0)
end


function Tests.backgroundBlocks()
    section = "backgroundBlocks"
    local Players = require "entities.players"
    -- Stations, tables and batteries: walked and shot through, taken back up with Shift and the interact key
    local Inventories = require "items.inventories"
    local who = Players.localPlayer
    local mx, my = map.center.x + 5, map.center.y + 40
    for i, name in ipairs({"WoodworkingStation", "Forge", "InfusionTable", "ArcaneTable", "ScribesDesk", "ManaBattery", "ManaController", "RemoteNode"}) do
        local block = map:newBlock(name, mx, my)
        map:set(mx, my, block)
        if block.placeParts ~= nil then block:placeParts() end
        local cells = block.cells ~= nil and block:cells() or {{mx, my}}
        local open = true
        for j, cell in ipairs(cells) do
            open = open and not map:isSolid(cell[1], cell[2])
            -- A part saved before 2026-12-24 had no held, and open only on a Lightning Rod
            if j > 1 then
                local part = map:get(cell[1], cell[2])
                part:load({dx = part.dx, dy = part.dy})
                open = open and not part.solid and not part.needsSupport
            end
        end
        check(name .. " is walked through", open)
        local had = Inventories.count(who.inventory, name)
        if block.input ~= nil then
            block.input = {item = "Stone", count = 1}
            check(name .. " with something in it stays", not block:pickUp(who) and map:get(mx, my) == block)
            block.input = false
        end
        check(name .. " is picked up", block:pickUp(who) and Inventories.count(who.inventory, name) == had + 1, name)
        local left = 0
        for j, cell in ipairs(cells) do left = left + (map:get(cell[1], cell[2]) and 1 or 0) end
        check(name .. " leaves nothing behind", left == 0, left)
        Inventories.remove(who.inventory, name, 1)
    end
    local battery = map:newBlock("ManaBattery", mx, my)
    map:set(mx, my, battery)
    battery:placeParts()
    battery.networkOwner = "Somebody else"
    check("another player's battery stays", not battery:pickUp(who) and map:get(mx, my) == battery)
    battery:destroy()
    local rod = map:newBlock("LightningRod", mx, my)
    map:set(mx, my, rod)
    rod:placeParts()
    local part = map:get(mx, my + 1)
    local saved = part:saveData()
    part:load(saved)
    check("a rod's parts still need it held", part.needsSupport and not part.solid)
    rod:destroy()
end


function Tests.unicorn()
    section = "unicorn"
    -- A charge runs through its player and hits once, it doesnt carry them along
    local Structures = require "world_utils.structures"
    local Players = require "entities.players"
    local world, state = currentWorld, game_state
    local ui = uihandler
    uihandler = {toast = function() end}
    check("its fight starts", require("tools.bossFight").start("Unicorn"))
    local player = Players.localPlayer
    local found = Structures.nearest("UnicornLair", math.floor(player.body:getX() / TILE_SIZE))
    local cell = Structures.cellsOf(found, "A")[1]
    map:get(cell.tx + map.center.x + 1, map.center.y + 1 - cell.ty):interact(player)
    local unicorn = Structures.bossOf(found.id)
    check("the bale calls it", unicorn ~= nil and unicorn.hpBar.maxHP == UNICORN_HP)
    local function step()
        manageHitbox()
        p_world:update(1 / 60)
        unicorn:update(1 / 60)
        player:checkContactDamage(1 / 60)
    end
    for i = 1, 30 do unicorn.state, unicorn.clock = "stunned", 9 step() end
    local y = player.body:getY()
    unicorn.body:setPosition(unicorn.altarX + 10 * TILE_SIZE, unicorn.body:getY())
    player.body:setPosition(unicorn.altarX + 4 * TILE_SIZE, y)
    unicorn.state, unicorn.clock = "scrape", 0
    player.contactImmunity, player.hpBar.regen = 0, 0
    player.combatStats.blockChance = 0      -- Its shield would block the hit now and then
    local hits, hp, steps = 0, player.hpBar.currentHP, 0
    repeat
        steps = steps + 1
        step()
        if player.hpBar.currentHP < hp then
            hits, hp = hits + 1, player.hpBar.currentHP
        end
    until steps > 200 or (unicorn.state ~= "charge" and unicorn.state ~= "scrape")
    check("a charge hits once", hits == 1, hits)
    check("and runs on past its player", unicorn.state == "stunned"
        and unicorn.body:getX() < unicorn.altarX - 10 * TILE_SIZE, (unicorn.body:getX() - unicorn.altarX) / TILE_SIZE)
    step()
    check("then it is solid again", unicorn.passes == false)

    -- Its beam reaches a player far across the hall
    for i = 1, 30 do unicorn.state, unicorn.clock = "stunned", 9 step() end
    unicorn.body:setPosition(unicorn.altarX + 14 * TILE_SIZE, unicorn.body:getY())
    player.body:setPosition(unicorn.altarX - 14 * TILE_SIZE, y)
    unicorn.side = -1
    unicorn:startCast(unicorn.beam, "beam")
    hp = player.hpBar.currentHP
    for i = 1, 150 do
        step()
        spells:update(1 / 60)
    end
    check("its beam reaches 28 tiles", player.hpBar.currentHP < hp)

    -- It rests less the lower its health is under half
    local function restAt(part)
        unicorn.hpBar.currentHP = unicorn.hpBar.maxHP * part
        unicorn:rest(1)
        return unicorn.clock
    end
    check("it rests the whole time down to half health", restAt(1) == 1 and restAt(0.5) == 1)
    check("and less and less under it", restAt(0.25) < 0.8 and restAt(0.01) < restAt(0.25)
        and restAt(0.01) >= UNICORN_LOW_REST, restAt(0.25))
    uihandler = ui
    currentWorld, game_state = world, state
    initVars()
end


function Tests.bossPush()
    section = "bossPush"
    -- Knockback works on every boss, by its weight(see Boss:push)
    local Players = require "entities.players"
    initVars()
    local player = Players.localPlayer
    local px, py = player.body:getWorldCenter()
    local x, y = px + 6 * TILE_SIZE, py - 40 * TILE_SIZE        -- In the open sky, on a floor of its own
    local floor = love.physics.newBody(p_world, x, y, "static")
    love.physics.newFixture(floor, love.physics.newRectangleShape(80 * TILE_SIZE, TILE_SIZE))
    player.body:setPosition(x - 8 * TILE_SIZE, y - 2 * TILE_SIZE)
    local function shoved(name, state, hits, fly)
        -- The most tiles it is off to the right and down in a state, against the same without the hits
        -- (the flying ones go back to their spot after it)
        local went = {}
        for try = 1, 2 do
            local boss = ENTITY_REGISTRY[name]:new(x, y)
            boss.body:setPosition(x, y - TILE_SIZE / 2 - boss.height / 2)
            boss.altarX, boss.altarY = x, y - TILE_SIZE
            boss.movement.maxSpeed = 0
            boss.nextAttack = function() end
            boss.fightOver = function() return false end
            boss.chargeSide, boss.chargeStall, boss.rushed, boss.stall, boss.side = -1, 0, {}, 0, -1
            boss.state, boss.clock = state, 9
            if try == 2 then
                for i = 1, hits do boss:push(KNOCKBACK_SPEED, fly and -KNOCKBACK_SPEED or -KNOCKBACK_LIFT * KNOCKBACK_SPEED) end
            end
            local bx, by = boss.body:getPosition()
            went[try] = {}
            for step = 1, 40 do
                player.hpBar.currentHP = player.hpBar.maxHP
                boss.lastAttack = nil
                boss:update(1 / 60)
                p_world:update(1 / 60)
                local nx, ny = boss.body:getPosition()
                went[try][step] = {(nx - bx) / TILE_SIZE, (ny - by) / TILE_SIZE}
            end
            went.state = boss.state
            boss:destroy()
        end
        local right, down = 0, 0
        for step = 1, 40 do
            local across, along = went[2][step][1] - went[1][step][1], went[2][step][2] - went[1][step][2]
            right = math.abs(across) > math.abs(right) and across or right
            down = math.abs(along) > math.abs(down) and along or down
        end
        return right, down, went.state
    end
    local pushes = {}
    for _, name in ipairs({"Unicorn", "KnightLord", "MagmaGolem", "StormElemental", "IcePhoenix", "MarshToad"}) do
        local one, many = shoved(name, "rest", 1), shoved(name, "rest", 8)
        pushes[name] = one
        check(name .. " is shoved back by a hit", one > 0.3, one)
        check(name .. " isnt thrown through its hall", many < 2.2 and many > one, many)
    end
    check("a golem is heavier than a unicorn", pushes.MagmaGolem < pushes.Unicorn * 0.7, pushes.MagmaGolem .. " / " .. pushes.Unicorn)
    for _, name in ipairs({"StormElemental", "IcePhoenix"}) do
        local _, up = shoved(name, "rest", 1, true)
        check(name .. " is shoved up in the air", up < -0.3, up)
    end
    for name, state in pairs({Unicorn = "charge", KnightLord = "rush"}) do
        local slowed, _, now = shoved(name, state, 3)
        check(name .. "'s run is slowed, not stopped", slowed > 0.3 and now == state, slowed .. " " .. now)
    end
    floor:destroy()
    initVars()
end


function Tests.bossFights()
    section = "bossFights"
    -- The fights for trying a boss(--boss, see tools/bossFight): the character is ready and nothing is saved
    local BossFight = require "tools.bossFight"
    local Structures = require "world_utils.structures"
    local Players = require "entities.players"
    local Inventories = require "items.inventories"
    local world, state = currentWorld, game_state
    for boss, setup in pairs(BossFight.SETUPS) do
        local ok, problem = BossFight.start(boss)
        check(boss .. " starts", ok, tostring(problem))
        local player = Players.localPlayer
        local fits = true
        for i, entry in ipairs(player.spellbook.spells) do
            local params = entry.spell:getParams()
            fits = fits and params ~= nil and params.complexity <= player.combatStats.maxComplexity
        end
        check(boss .. ": every spell can be cast", fits and #player.spellbook.spells == #setup.spells)
        check(boss .. ": level, health and gear", player.level == setup.level and player.hpBar.currentHP == player.hpBar.maxHP
            and player.equipment.mainHand and player.equipment.chest)
        local def = nil
        for i, each in ipairs(STRUCTURE_REGISTRY) do if each.boss == boss then def = each end end
        local summon = setup.summon or def.summon
        check(boss .. ": it can be called", summon == nil or Inventories.count(player.inventory, summon) > 1)
        if def ~= nil then
            local found = Structures.nearest(def.name, math.floor(player.body:getX() / TILE_SIZE))
            check(boss .. ": its guards are dead", Structures.guardsLeft(found.id) == 0)
        else
            -- The storm's altar: a rod put in it is ready to call it
            local ready = false
            for block in pairs(map.tickers) do ready = ready or block.name == "LightningRod" and block:isReady() end
            check(boss .. ": nothing is called yet", not ready)
            local px, py = player.body:getWorldCenter()
            local mx = math.floor(px / TILE_SIZE) + 3 + map.center.x + 1
            for row = math.floor(py / TILE_SIZE) - 6, math.floor(py / TILE_SIZE) + 6 do
                local my = map.center.y + 1 - row
                local under = map:get(mx, my)
                if under ~= nil and under.name == "ArcaniteStone" then
                    local rod = map:newBlock("LightningRod", mx, my + 1)
                    map:set(mx, my + 1, rod)
                    rod:placeParts()
                    ready = rod:isReady()
                    break
                end
            end
            check(boss .. ": a rod in its altar calls it", ready)
        end
        check(boss .. ": the world is never saved", currentWorld == nil)
        local y = player.body:getY()
        for step = 1, 60 do manageHitbox() p_world:update(1 / 60) end
        check(boss .. ": the player stands on the floor", math.abs(player.body:getY() - y) < TILE_SIZE, player.body:getY() - y)
    end
    check("a boss without a fight says so", BossFight.start("Nobody") == false)
    currentWorld, game_state = world, state
    initVars()
end


function Tests.pathfinder()
    -- The route search on drawn maps(see world_utils/pathfinder): # solid, - platform, L lift, S start, G goal
    local Pathfinder = require "world_utils.pathfinder"
    local function find(rows)
        local at, from, to = {}, nil, nil
        for y, row in ipairs(rows) do
            for x = 1, #row do
                local char = row:sub(x, x)
                at[x .. "," .. y] = char
                from = char == "S" and {x, y} or from
                to = char == "G" and {x, y} or to
            end
        end
        local grid = {
            solid = function(x, y) local c = at[x .. "," .. y] return c == nil or c == "#" or c == "L" end,
            platform = function(x, y) return at[x .. "," .. y] == "-" end,
            lift = function(x, y)
                for down = 1, 12 do
                    local c = at[x .. "," .. y + down]
                    if c == "L" then return true elseif c == nil or c == "#" then return false end
                end
                return false
            end,
        }
        local finder = Pathfinder.new(grid, AUTOMATON_BODY)
        local box = {1, 1, #rows[1], #rows}
        local survey = finder:survey(from[1], from[2], box)
        while not survey:step(10) do end
        return finder:route(from[1], from[2], to[1], to[2], box), survey.safe[Pathfinder.key(to[1], to[2])] == true, finder, at, box, from, to
    end
    local route, safe, finder, at, box, from, to = find({"......", "......", "S....G", "######"})
    check("walks over flat ground", route and #route == 5 and safe)
    -- A wall is built in the way: the same search sees it once it is told
    for y = 1, 3 do at["3," .. y] = "#" finder:changed(3, y) end
    check("a wall built in the way ends it", finder:route(from[1], from[2], to[1], to[2], box) == nil)
    route, safe = find({"........", "........", "........", "........", "....G...", "....####", "S...####", "########"})
    check("jumps up a wall", route and safe)
    route = find({"........", "........", "....G...", "....####", "....####", "....####", "....####", "....####", "S...####", "########"})
    check("not up one too high", route == nil)
    route, safe = find({"..........", "..........", "..........", "..........", "S........G", "####..####", "####..####", "####..####", "####..####", "####..####", "####..####", "##########"})
    check("jumps over a gap", route and safe)
    route, safe = find({"......", "......", "S.....", "##....", "##....", "##....", "##....", "##....", "##....", "##...G", "######"})
    check("a drop is one way", route and not safe)
    route, safe = find({"......", "..G...", "......", "......", "-----#", "......", "......", "S.....", "######"})
    check("nothing to stand on is nowhere to go", route == nil)
    route, safe = find({"......", "......", "......", "..G...", "-----#", "......", "......", "S.....", "######"})
    check("up and down through a platform", route and safe)
    route, safe = find({"........", "........", "......G.", "###..###", "#......#", "#......#", "#......#", "#......#", "#......#", "#......#", "#S.....#", "####L###"})
    check("a lift takes it up and back", route and safe)
    route = find({"........", "......G.", "###.####", "#......#", "#..#...#", "#......#", "#......#", "#......#", "#......#", "#S.....#", "###L####"})
    check("not past a roof over the lift", route == nil)
    route = find({"......", "S.##.G", "######"})
    check("no squeezing through", route == nil)
end


function Tests.boundAutomaton()
    -- An automaton in the drawn base(see tools/automatonTest), platforms and lifts under a player, and its copy when joined
    local AutomatonTest = require "tools.automatonTest"
    local Simulation = require "world_utils.simulation"
    local Players = require "entities.players"
    local Pathfinder = require "world_utils.pathfinder"
    local EntitySync = require "network.entitySync"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(7)
    local core = AutomatonTest.start(true)[1]
    local player = Players.localPlayer
    local function step(command)
        manageHitbox()
        p_world:update(1 / 60)
        require("entities.playerInput").apply(player, command ~= "menu" and {keys = {}, jump = command == "jump", aimUp = command == "up",
            aimDown = command == "down", right = command == "right"} or nil, 1 / 60)
        Simulation.update(1 / 60)
        map.automatons:update()
    end
    local floors = {}
    for i = 1, 60 * 50 do
        step()
        local tx, ty = nil, nil
        if core.automaton.route == nil and core.automaton.grounded then tx, ty = core.automaton:locate() end
        if ty ~= nil then floors[ty] = true end
    end
    local automaton = core.automaton
    local count = 0
    for row in pairs(floors) do count = count + 1 end
    check("it walks its area", automaton.arrivals >= 5 and automaton.failures == 0 and automaton.rescues == 0,
        automaton.arrivals .. " " .. automaton.failures .. " " .. automaton.rescues)
    check("on several floors", count >= 2, count)
    check("only blocks touch it", #map.automatons.list == 1 and #map.enemies.enemies == 0)

    -- A player and a platform, over the middle of the ground floor
    local px, py = player.body:getPosition()
    local tx, ty = math.floor(px / TILE_SIZE), math.floor(py / TILE_SIZE)
    local left, top = select(1, core:tilePos()) - 11, select(2, core:tilePos()) - 13
    player.body:setPosition((left + 17.5) * TILE_SIZE, (top + 8) * TILE_SIZE - player.height / 2 - 1)
    for i = 1, 40 do step() end
    local feet = player.body:getY() + player.height / 2
    check("a player stands on a platform", player.grounded and math.abs(feet - (top + 8) * TILE_SIZE) < 3, feet - (top + 8) * TILE_SIZE)
    for i = 1, 60 do step("down") end
    check("and drops through it", player.body:getY() > (top + 9) * TILE_SIZE)
    -- The lift, from the ground floor to its top and down again
    player.body:setPosition((left + 24.5) * TILE_SIZE, (top + 14) * TILE_SIZE - player.height / 2 - 1)
    player.body:setLinearVelocity(0, 0)
    for i = 1, 20 do step() end
    local start = player.body:getY()
    for i = 1, 40 do step("up") end
    local high = player.body:getY()
    check("a lift carries it up", high < start - TILE_SIZE * 2, (start - high) / TILE_SIZE)
    for i = 1, 60 do step() end
    check("it stays there without a key", math.abs(player.body:getY() - high) < 4, player.body:getY() - high)
    for i = 1, 10 do step("up") end
    high = player.body:getY()
    for i = 1, 60 do step("menu") end
    check("nor with a menu open", math.abs(player.body:getY() - high) < 4, player.body:getY() - high)
    for i = 1, 200 do step("jump") end
    local lift = nil
    for each in pairs(map.lifts) do lift = each end
    check("up to the top of the column", math.abs(player.body:getY() + player.height / 2 - (lift:top() + 1) * TILE_SIZE) < 3)
    for i = 1, 150 do step("down") end
    check("and down again", math.abs(player.body:getY() - start) < 3)

    -- Its core: saved with its owner and area, and only the owner uses it
    local controller = core.controller
    local again = savedCore(core)
    check("a core keeps its owner and area", again:ownerName() == player.name and again.radius == core.radius and controller:hasOwnState())
    -- A joined player's screen: the area goes to the host, whose it is never does
    check("a joined player sets its area", screenChanges(player, core, function(data, all)
        data.radius, all.networkOwner = 8, "Somebody"
    end) and core.radius == 8 and core:ownerName() == player.name and controller.cores[1] == core and core.automaton == automaton)
    core:setRadius(99)
    check("its area has a limit", core.radius == core.info.range)
    check("others cant pick it up", not controller:mayUse({name = "Somebody"}) and controller:mayUse(player))

    -- A joined computer: a copy apart from the enemies
    player.body:setPosition(automaton.body:getPosition())
    local snapshot = EntitySync.snapshotFor(player)
    check("joined players are told", #snapshot.automatons == 1 and #snapshot.enemies == 0)
    map.automatons:remove(automaton)
    snapshot.n = 1
    EntitySync.reset()
    EntitySync.apply(snapshot)
    local copy = map.automatons.list[1]
    check("and get a copy", copy ~= nil and copy ~= automaton and copy.remote and #map.enemies.enemies == 0)
    EntitySync.clientStep(1 / 60)
    check("bad news doesnt break it", pcall(copy.applyNetState, copy, {facing = 3, land = {}, floating = "x"}))
    EntitySync.apply({n = 2, enemies = {}, drops = {}})
    check("which goes with it", #map.automatons.list == 0)
    EntitySync.reset()
    map.automatons:add(automaton)

    -- Without its core it is gone
    controller:destroy()
    step()
    check("it goes with its core", #map.automatons.list == 0 and automaton.body:isDestroyed() and next(map.watchers) == nil)
    currentWorld, game_state = world, state
    initVars()
end


function Tests.remoteNode()
    section = "remote node"
    -- A far base joined to its owner's Mana Controller(see blocks/remoteNode, ManaNetwork.payRemotes)
    local ManaNetwork = require "world_utils.manaNetwork"
    local LiveSync = require "network.liveSync"
    local Players = require "entities.players"
    local world = currentWorld
    initVars()
    local me = Players.localPlayer
    me.name = me.name or "Al"
    me.manaBar.manaRegen = 0
    local px, py = me:mapCenter()
    px, py = math.floor(px) + 2, math.floor(py) + 60        -- High up, off the ley lines of the ground
    local function put(name, mx, my, owner)
        local block = map:newBlock(name, mx, my)
        block.networkOwner = owner or me.name
        map:set(mx, my, block)
        if block.placeParts ~= nil then block:placeParts() end
        return block
    end
    local function wait(seconds)
        for i = 1, seconds * 10 do ManaNetwork.update(0.1) end
    end
    for i, input in ipairs(BLOCK_REGISTRY.RemoteNode.recipes[1].inputs) do
        check("made from a real " .. input.item, ITEM_REGISTRY[input.item] ~= nil)
    end
    local node = put("RemoteNode", px + 300, py)
    local battery = put("ManaBattery", px + 303, py)
    battery.mana = 200
    wait(1.5)
    check("nothing without a controller", node.remoteState == "none" and not ManaNetwork.isOn(battery) and battery.mana == 200)
    local controller = put("ManaController", px, py)
    controller.mana = 300 * REMOTE_NODE_UPKEEP * (REMOTE_NODE_WAKE - 1)
    wait(2.5)
    check("off until there is mana for it", node.remoteState == "off" and not ManaNetwork.isOn(battery) and node.away == 300, node.remoteState)
    check("and it takes none", math.abs(controller.mana - 300 * REMOTE_NODE_UPKEEP * (REMOTE_NODE_WAKE - 1)) < 0.001 or ManaNetwork.leyRate(controller) > 0)
    controller.mana = 500
    wait(2.5)
    check("then it is joined", node.remoteState == "on" and ManaNetwork.isOn(battery) and ManaNetwork.isOn(node), node.remoteState)
    check("the mana is shared both ways", #ManaNetwork.batteriesOf(controller) == 2 and #ManaNetwork.batteriesOf(battery) == 2)
    local before = ManaNetwork.stored(controller)
    local rate = ManaNetwork.leyRate(controller)
    wait(10)
    local paid = before + rate * 10 - ManaNetwork.stored(controller)
    check("for mana by its distance", math.abs(paid - 10 * 300 * REMOTE_NODE_UPKEEP) < 300 * REMOTE_NODE_UPKEEP + 0.01, paid)
    check("its controller counts it", controller.remotesOn == 1 and controller.remotesOff == 0 and math.abs(controller.remotesTake - 3) < 0.001
        and math.abs(controller.netRoom - MANA_CONTROLLER_CAPACITY - MANA_BATTERY_CAPACITY) < 0.001)

    -- The controller fills first and is used last, whichever is nearer
    controller.mana, battery.mana = 400, 400
    ManaNetwork.take(controller, 100)
    check("batteries are used before the controller", controller.mana == 400 and battery.mana == 300, controller.mana .. " " .. battery.mana)
    ManaNetwork.take(controller, 350)
    check("then the controller", controller.mana == 350 and battery.mana == 0)
    local near = put("ManaBattery", px + 3, py)
    local fill = {me.body:getPosition()}
    local bx, by = near:beamPoint()
    me.body:setPosition(bx, by)
    me.manaBar.currentMana, me.manaBar.manaRegen = me.manaBar.maxMana, 100
    controller.mana = MANA_CONTROLLER_CAPACITY - 50
    ManaNetwork.update(0.1)
    check("a player's mana goes to the controller first", controller.mana > MANA_CONTROLLER_CAPACITY - 50 and near.mana == 0, near.mana)
    ManaNetwork.update(0.5)
    ManaNetwork.update(0.1)
    check("and to the batteries once it is full", controller.mana == MANA_CONTROLLER_CAPACITY and near.mana > 0, controller.mana .. " " .. near.mana)
    me.manaBar.manaRegen = 0
    me.body:setPosition(fill[1], fill[2])
    near:destroy()
    controller.mana = 500

    -- One pays for a place, however many there are
    local second = put("RemoteNode", px + 306, py)
    second.linked = true
    wait(1.5)
    local states = {node.remoteState, second.remoteState}
    table.sort(states)
    check("a second one there costs nothing", table.concat(states, " ") == "near on" and controller.remotesOn == 1, table.concat(states, " "))
    second:destroy()
    -- Another player's isnt joined to it
    local theirs = put("RemoteNode", px + 600, py, "Somebody")
    theirs.linked = true
    wait(1.5)
    check("another player's stays theirs", theirs.remoteState == "none" and not ManaNetwork.isOn(theirs) and ManaNetwork.ownerOf(theirs) == "Somebody")
    theirs:destroy()

    -- A joined computer goes by the host's word
    local list = LiveSync.collect(true)
    node.linked, node.remoteState, node.networkOn = false, "none", false
    ManaNetwork.follow(0)
    check("a joined computer unlinks it", #ManaNetwork.batteriesOf(controller) == 1)
    LiveSync.apply(list)
    ManaNetwork.follow(0)
    check("and links it when the host says so", #ManaNetwork.batteriesOf(controller) == 2 and node.remoteState == "on")

    -- Saved as it was
    local again = BLOCK_REGISTRY.RemoteNode:new(0, 0, TILE_SIZE, TILE_SIZE)
    again:load(node)       -- The map saves a plain copy of it
    check("a joined one is saved joined", again.linked == true)

    controller.mana, battery.mana = 0, 0
    if ManaNetwork.leyRate(controller) < node.upkeep then
        wait(2.5)
        check("without mana it goes off", node.remoteState == "off" and not ManaNetwork.isOn(battery) and controller.remotesOff == 1, node.remoteState)
    end
    battery.mana = 5000
    wait(2.5)
    if ManaNetwork.leyRate(controller) == 0 then
        check("the far side's mana doesnt bring it back", node.remoteState == "off")
    end
    -- Near its controller it is a node like any other
    node:destroy()
    node = put("RemoteNode", px + 5, py)
    controller.mana = 100
    wait(3)
    check("next to its controller it costs nothing", node.remoteState == "near" and ManaNetwork.isOn(node) and controller.mana >= 100)
    controller:destroy()
    wait(1)
    check("without the controller it is off again", node.remoteState == "none" and not ManaNetwork.isOn(node))
    currentWorld = world
    initVars()
end


function Tests.manaController()
    section = "mana controller"
    -- A core of every metal(see items/automatonCores): each better at what an automaton can do, never at how strong it is
    local AutomatonTest = require "tools.automatonTest"
    local Simulation = require "world_utils.simulation"
    local ManaNetwork = require "world_utils.manaNetwork"
    local Building = require "world_utils.building"
    local Orders = require "items.orders"
    local Inventories = require "items.inventories"
    local Players = require "entities.players"
    local world, state = currentWorld, game_state
    local controller = AutomatonTest.start(true)[1].controller
    local player = Players.localPlayer
    local names = {"CopperAutomatonCore", "IronAutomatonCore", "ArcaniteAutomatonCore"}
    local forge, before = 0, nil
    local core = nil
    for i, name in ipairs(names) do
        local info, recipe = ITEM_REGISTRY[name].automatonCore, ITEM_REGISTRY[name].recipes[1]
        local from = false
        for j, input in ipairs(recipe.inputs) do
            check(name .. " takes a real " .. input.item, ITEM_REGISTRY[input.item] ~= nil)
            from = from or input.item == names[i - 1]
            if i == 1 then check("the first is made before iron", not input.item:find("Iron")) end
        end
        check(name .. " is made from the one before, at a better forge", (i == 1 or from) and recipe.tier > forge, recipe.tier)
        check(name .. " does more than it", before == nil or info.range > before.range and info.orders > before.orders and info.carry > before.carry)
        check(name .. " says what it does", #ITEM_REGISTRY[name].tooltipLines() == 4)
        forge, before = recipe.tier, info

        -- In its slot, and a joined player's screen asks for more than it can
        controller:takeOut(1)
        core = controller:putIn(1, name)
        check("a new " .. name .. " is as it should", core.radius <= info.range and #core.carried.slots == info.carry and core:atController())
        screenChanges(player, core, function(data)
            data.radius, data.orders = 99, {}
            for j = 1, 9 do data.orders[j] = {make = Orders.all()[j].key} end
            data.points = {{dx = info.range, dy = 0}, {dx = info.range + 1, dy = 0}}
        end)
        check("a joined player gets no more out of it", core.radius == info.range and #core.orders == info.orders and #core.points == 1,
            core.radius .. " " .. #core.orders .. " " .. #core.points)
        local again = savedCore(core)
        check("it is saved with all of it", again.name == name and again.radius == info.range and #again.orders == info.orders and #again.points == 1
            and #again.carried.slots == info.carry and again:ownerName() == player.name)
        for j = 1, 3 do core:teach("Guard " .. j, require("magic.spell"):new("Bullet", {"Damage"})) end
        check("it knows one spell", #core.spells == 1)
    end
    for name, class in pairs(BLOCK_REGISTRY) do
        for i, recipe in ipairs(name == "ManaController" and class.recipes or {}) do
            for j, input in ipairs(recipe.inputs) do
                check("the controller is made before iron, from a real " .. input.item, ITEM_REGISTRY[input.item] ~= nil and not input.item:find("Iron"))
            end
        end
    end

    -- The biggest area is learned in time, a little each step
    local seconds, most, steps = 0, 0, 0
    while core.survey == nil and steps < 6000 do
        local t = love.timer.getTime()
        core:plan(1 / 60)
        t = love.timer.getTime() - t
        seconds, most, steps = seconds + t, math.max(most, t), steps + 1
    end
    print(string.format("  widest area: learned in %.1f s, %.2f ms a step, at most %.2f ms", steps / 60, seconds / steps * 1000, most * 1000))
    check("the widest area is learned in under 20 s", core.survey ~= nil and steps < 1200, steps / 60)

    -- Slots open with its owner's level
    local open = {}
    for i, level in ipairs({1, 9, 10, 25, 50, 90}) do
        controller.ownerLevel, open[i] = level, 0
        for slot = 1, MANA_CONTROLLER_SLOTS do open[i] = open[i] + (controller:isOpen(slot) and 1 or 0) end
    end
    check("a slot every ten levels", table.concat(open, " ") == "1 1 2 3 6 6", table.concat(open, " "))

    -- One for every player
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            manageHitbox()
            p_world:update(1 / 60)
            ManaNetwork.update(1 / 60)
            Simulation.update(1 / 60)
            map.automatons:update()
            if done ~= nil and done() then return i / 60 end
        end
    end
    step(1)
    local px, py = player.body:getPosition()
    player.inventory.slots[1], player.hotbarSlot = {item = "ManaController", count = 1}, 1
    local target = Building.target(player, px, py - 3 * TILE_SIZE)
    check("a second controller cant be placed", not target.ok and target.reason:find("already") ~= nil, target.reason)
    controller.networkOwner = "Somebody"
    check("somebody else's doesnt count", ManaNetwork.controllerOf(player.name) == nil)
    controller.networkOwner = player.name
    player.inventory.slots[1] = false
    check("it isnt picked up with a core inside", not controller:pickUp(player) and map:peek(controller.mx, controller.my) == controller)

    -- A spot of its own, near a node of the network
    local tx, ty = core:tilePos()
    local ok, why = core:pickSpot(tx + 12, ty)
    check("not far from the network", ok == false and why:find("network") ~= nil and core:atController(), why)
    local conduit
    for i = 1, 3 do
        conduit = map:newBlock("ManaConduit", controller.mx + 1 + i * 4, controller.my + 3)
        conduit.networkOwner = player.name
        map:set(conduit.mx, conduit.my, conduit)
    end
    step(3)
    core.points = {{dx = 1, dy = 0}}
    local first = core.automaton
    check("near a conduit it is", first ~= nil and core:pickSpot(tx + 12, ty - 2) == true and core.mx == controller.mx + 12 and #core.points == 0)
    check("on the floor under the click", select(2, core:tilePos()) == ty, select(2, core:tilePos()))
    check("its automaton starts again there", step(6, function() return core.automaton ~= nil and core.automaton ~= first end) ~= nil
        and math.abs(core.automaton.body:getX() - core.x) < 5 * TILE_SIZE and first.body:isDestroyed())
    check("the spot is saved", (function() local again = savedCore(core) return again.mx == core.mx and again.my == core.my end)())
    check("a joined player moves it back", screenChanges(player, core, function(data) data.spot = {x = controller.mx, y = controller.my} end)
        and core:atController() and core.automaton == nil)
    screenChanges(player, core, function(data) data.spot = {x = "a", y = math.huge} end)
    check("nonsense doesnt", core:atController())
    player.body:setPosition(px + 300 * TILE_SIZE, py)
    check("its owner may from far away", screenChanges(player, core, function(data) data.radius = 9 end) and core.radius == 9)
    controller.networkOwner = "Somebody"
    check("nobody else may", not screenChanges(player, core, function(data) data.radius = 7 end) and core.radius == 9)
    controller.networkOwner = player.name

    -- It works where its spot runs, the controller can be far away
    local far = controller.mx + 300
    core:setSpot(far, core.my)
    player.body:setPosition(core.x, map:surfaceY(core.x / TILE_SIZE) - 60)
    local _, sy = map:mapToTile(far, 1)
    local floor = math.floor(map:surfaceY(core.x / TILE_SIZE) / TILE_SIZE) - 1
    core:setSpot(loveToMap(core.x, floor * TILE_SIZE))
    check("its automaton works far from the controller", step(8, function() return core.automaton ~= nil end) ~= nil)
    player.body:setPosition(px, py)
    step(1)
    check("and waits while nobody is there", core.automaton == nil or not core.automaton.body:isActive())
    core:setSpot(controller.mx, controller.my)

    -- Taken out by a joined player's screen: what it carried lies next to the controller
    step(4)
    Inventories.add(core.carried, "Stone", 3)
    local lost = core.automaton
    screenChanges(player, core, function(data, all) all.cores[1] = false end)
    local stones = 0
    for i, drop in ipairs(map.drops.queue) do
        if drop.item == "Stone" then stones = stones + drop.count end
    end
    check("a core taken out lets go of what it carried", controller.cores[1] == false and stones == 3 and lost.body:isDestroyed()
        and #map.automatons.list == 0, stones)
    screenChanges(player, {controller = controller, index = 1}, function(data, all)
        all.cores[1] = {name = "Stone"}
        all.cores[2] = {name = "CopperAutomatonCore"}
        all.work = {false, {name = "CopperAutomatonCore", carried = {slots = {{item = "IronBar", count = 99}}}}}
    end)
    check("only cores go in, with empty hands", controller.cores[1] == false and controller.cores[2].name == "CopperAutomatonCore"
        and Inventories.isEmpty(controller.cores[2].carried))
    controller:takeOut(2)
    check("without cores it is picked up", controller:pickUp(player) and map:peek(controller.mx, controller.my) == nil)
    currentWorld, game_state = world, state
    initVars()
end


function Tests.automatonOrders()
    -- An automaton's crafting orders(see items/orders, entities/automatonWork) in the drawn base: a chest full of materials
    local AutomatonTest = require "tools.automatonTest"
    local Orders = require "items.orders"
    local Items = require "items.items"
    local Inventories = require "items.inventories"
    local Simulation = require "world_utils.simulation"
    local ScreenSync = require "network.screenSync"
    local Players = require "entities.players"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 7)
    local core = AutomatonTest.start(true)[1]
    local player = Players.localPlayer
    local places = Orders.places(core)
    local stock, other = nil, nil
    for i, chest in ipairs(places.chests) do
        if Inventories.isEmpty(chest.inventory) then other = chest else stock = chest end
    end
    local forge, bench = places.stations.Forge[1], places.stations.WoodworkingStation[1]
    check("the area's chests and stations are found", stock ~= nil and other ~= nil and forge ~= nil and bench ~= nil)
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            manageHitbox()
            p_world:update(1 / 60)
            Simulation.update(1 / 60)
            map.automatons:update()
            if done ~= nil and i % 15 == 0 and done() then return i / 60 end
        end
        return nil
    end
    local function make(output, station)
        for i, each in ipairs(Orders.all()) do
            if each.output == output and (station == nil or each.station == station) then return each end
        end
    end
    local function cellOf(block) return {x = block.mx, y = block.my} end
    local function total(name)
        -- Everywhere it can be
        local sum = Inventories.count(stock.inventory, name) + Inventories.count(other.inventory, name) + Inventories.count(core.carried, name)
        for i, slot in ipairs({forge.input, forge.fuel, forge.output}) do
            if slot and slot.item == name then sum = sum + slot.count end
        end
        for i, drop in ipairs(map.drops.drops or map.drops.list or {}) do
            if drop.item == name then sum = sum + drop.count end
        end
        return sum
    end
    local function said() return core.automaton.orderStates and core.automaton.orderStates[1] and core.automaton.orderStates[1].text or "nothing" end

    -- No recipe asks for the same thing twice(an item and its group), an automaton would never have enough of both
    local twice = nil
    for i, each in ipairs(Orders.all()) do
        for j, a in ipairs(each.inputs) do
            for k, b in ipairs(each.inputs) do
                if j ~= k and a.item ~= nil and (a.item == b.item or (ITEM_REGISTRY[a.item].group or 1) == b.group) then twice = each.key end
            end
        end
        if Orders.find(each.key) ~= each then twice = each.key .. " (key)" end
    end
    check("every recipe can be ordered", twice == nil, twice)

    -- At a station: from one chest into the other, as many as it is told to keep
    local chest = make("WoodenChest")
    local order = Orders.new(chest)
    order.from, order.to, order.keep = cellOf(stock), cellOf(other), 5
    core.orders = {order}
    local wood = total("OakWood")
    local time = step(150, function() return Inventories.count(other.inventory, "WoodenChest") >= 5 end)
    check("it makes what it is told to", time ~= nil, said() .. " " .. total("WoodenChest"))
    step(15)
    check("and stops there", total("WoodenChest") == 5 and wood - total("OakWood") == 5 * chest.inputs[1].count and Inventories.isEmpty(core.carried),
        total("WoodenChest") .. " " .. wood - total("OakWood"))
    check("and says so", said():find("Enough") ~= nil and not core.automaton.stuck, said())

    -- Over time, in the forge: the ore and the fuel in, the bars out
    local bar = make("IronBar")
    core.orders = {Orders.new(bar)}
    core.orders[1].to, core.orders[1].keep = cellOf(other), 12
    local ore = total("IronOre")
    time = step(300, function() return Inventories.count(other.inventory, "IronBar") >= 12 end)
    check("it smelts", time ~= nil, said() .. " " .. total("IronBar") .. " " .. forge.state)
    step(20)
    check("as many as told, out of as much ore", total("IronBar") == 12 and ore - total("IronOre") == 12 * bar.process.input.count,
        total("IronBar") .. " " .. ore - total("IronOre"))

    -- The order is taken back halfway: what it carries goes back
    core.orders = {Orders.new(chest)}
    core.orders[1].from = cellOf(stock)
    wood = total("OakWood") + total("WoodenChest") * chest.inputs[1].count
    step(120, function() return Inventories.count(core.carried, "OakWood") > 0 end)
    check("it carries what it needs", not Inventories.isEmpty(core.carried))
    core.orders = {}
    step(60, function() return Inventories.isEmpty(core.carried) end)
    check("and puts it back", Inventories.isEmpty(core.carried) and total("OakWood") + total("WoodenChest") * chest.inputs[1].count == wood,
        total("OakWood"))

    -- It falls with its hands full, and the core is saved like that
    core.orders = {Orders.new(chest)}
    step(120, function() return Inventories.count(core.carried, "OakWood") > 0 end)
    local again = savedCore(core)
    check("orders and what it carries are saved", Orders.same(again.orders[1], core.orders[1])
        and Inventories.count(again.carried, "OakWood") == Inventories.count(core.carried, "OakWood"))
    core.automaton:die()
    step(AUTOMATON_REFORM + 60, function() return core.automaton ~= nil and not core.automaton.dying and total("WoodenChest") >= 7 end)
    check("nothing is lost when it falls", total("OakWood") + total("WoodenChest") * chest.inputs[1].count == wood, total("OakWood"))

    -- Chests go by the name a player gave them
    local ChestBlock = require "blocks.chestBlock"
    local told, tell = {}, ChestBlock.onNamed
    ChestBlock.onNamed = function(each) table.insert(told, each.customName) end
    other:rename("  Iron\nand " .. string.rep("\195\169", 40))
    check("a name is one short line", other.customName == "Iron and " .. string.rep("\195\169", CHEST_NAME_LENGTH - 9), other.customName)
    check("never nonsense", ChestBlock.cleanName("\255\254") == false and ChestBlock.cleanName({}) == false and ChestBlock.cleanName("   ") == false)
    local copyChest = map:newBlock("WoodenChest", other.mx, other.my)
    copyChest:load(other:saveData())
    check("it is saved", copyChest.customName == other.customName and copyChest:title() == other.customName)
    check("and only told for the chest in the world", #told == 1, #told)
    local named, unnamed = ScreenSync.contentsOf(other), ScreenSync.contentsOf(other)
    unnamed.customName = false
    ScreenSync.applyContents(other, unnamed)
    check("a joined player can take it off", other.customName == false and other:title() == "Wooden Chest" and #told == 2, other.customName)
    ScreenSync.applyContents(other, named)
    check("or give one", other.customName == named.customName and #told == 3)
    local empty = map:newBlock("WoodenChest", 1, 1)
    check("a plain empty chest is saved as its name only", not empty:hasOwnState())
    empty:rename("Ores")
    check("a named one whole", empty:hasOwnState() and empty:tooltip():find("^Ores") ~= nil)
    ChestBlock.onNamed = tell
    other:rename("Goods")

    -- What it says when it cant
    local function after(change)
        core.automaton.job, core.automaton.lookForWork, core.automaton.orderStates = nil, 0, nil
        change()
        step(40, function() return core.automaton.orderStates ~= nil and core.automaton.job == nil and core.automaton.stuck end)
        return core.automaton.stuck and said() or "not stuck: " .. said()
    end
    core.orders = {}
    step(60, function() return Inventories.isEmpty(core.carried) end)
    local text = after(function() core.orders = {Orders.new(make("IronChest"))} core.orders[1].from = cellOf(bench) end)
    check("its chest is gone", text:find("gone") ~= nil, text)
    text = after(function()
        core.orders = {Orders.new(chest)}
        core.orders[1].to = cellOf(other)
        for i = 1, other.inventory.size do other.inventory.slots[i] = other.inventory.slots[i] or {item = "Dirt", count = Items.maxStack("Dirt")} end
        for i, slot in ipairs(other.inventory.slots) do slot.count = Items.maxStack(slot.item) end
    end)
    check("no room, by its name", text == "Goods is full", text)
    text = after(function() core.orders[1].to = false; map:set(bench.mx, bench.my, nil) end)
    check("no station", text:find("No Woodworking") ~= nil, text)
    text = after(function()
        for i, slot in ipairs(stock.inventory.slots) do
            if slot and slot.item == "Stone" then stock.inventory.slots[i] = false end
        end
        core.orders = {Orders.new(make("Forge"))}
    end)
    check("no ingredients", text:find("Needs 20 Stone") ~= nil, text)

    -- A stack somebody built is never an ingredient
    check("built tools arent used up", not Orders.counts({item = "OakWood", count = 1, data = {}}, {item = "OakWood"}))

    -- A joined player orders things, and cant change what it carries
    check("a joined player gives orders", screenChanges(player, core, function(data)
        data.orders = {{make = chest.key, from = {x = 1.5, y = "no"}, keep = 1e99}, {make = "nonsense"}, {make = bar.key, keep = 7}}
        data.carried = {slots = {{item = "IronBar", count = 99}}}
    end) and #core.orders == 2 and core.orders[2].keep == 7
        and core.orders[1].from == false and core.orders[1].keep == false and Inventories.count(core.carried, "IronBar") == 0)
    local copy = ENTITY_REGISTRY.Automaton:new(0, 0)
    copy.core, copy.remote = core, true
    copy:applyNetState(core.automaton:netState())
    check("and sees how they go", copy.coreAt.x == core.controller.mx and copy.coreAt.slot == 1 and pcall(copy.applyNetState, copy, {orders = 3, at = "x", carry = {}}))
    copy:destroy()

    map.automatons:update()
    currentWorld, game_state = world, state
    initVars()
end


function Tests.guardAutomaton()
    -- An automaton taught a Damage spell guards the drawn base(see tools/automatonTest): it kills what comes in, is hurt and
    -- comes back, and its screen's changes reach the host
    local AutomatonTest = require "tools.automatonTest"
    local Simulation = require "world_utils.simulation"
    local Players = require "entities.players"
    local Spell = require "magic.spell"
    local Automaton = ENTITY_REGISTRY.Automaton
    local ScreenSync = require "network.screenSync"
    local EntitySync = require "network.entitySync"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(11)
    local core = AutomatonTest.start(true)[1]
    local player = Players.localPlayer
    local left, top = select(1, core:tilePos()) - 11, select(2, core:tilePos()) - 13
    local function step(times, watch)
        for i = 1, times do
            manageHitbox()
            p_world:update(1 / 60)
            spells:update(1 / 60)
            Simulation.update(1 / 60)
            map.automatons:update()
            map.enemies:update(1 / 60)
            if watch ~= nil and watch() then return i end
        end
        return nil
    end
    local function zombie(tx, ty, level)
        local enemy = ENTITY_REGISTRY.Zombie:new((left + tx + 0.5) * TILE_SIZE, (top + ty) * TILE_SIZE - PLAYER_HEIGHT / 2)
        require("components.stats.levels").setLevel(enemy, level or 1, enemy.build)
        map.enemies:addEnemy(enemy)
        return enemy
    end
    player.hpBar.maxHP, player.hpBar.currentHP, player.level = 1e9, 1e9, 10
    player.body:setPosition((left + 27) * TILE_SIZE, (top + 4) * TILE_SIZE - player.height / 2 - 1)   -- Out of the way, on top
    step(120)
    local automaton = core.automaton
    check("without a spell it isnt a guard", not automaton:isGuard() and map.automatons:nearestGuard(0, 0) == nil)
    local hp = automaton.hpBar.currentHP
    automaton:damage(10)
    check("and nothing hurts it", automaton.hpBar.currentHP == hp)

    -- What it can learn
    local shot = Spell:new("Bullet", {"Damage"})
    check("Damage makes a guard", Automaton.fights(shot) and not Automaton.fights(Spell:new("Bullet", {"Dig"}))
        and Automaton.fights(Spell:new("Bullet", {{"OnHit", Spell:new("Area", {"Damage"})}})))
    check("it learns a bullet", (core:canTeach(shot)))
    check("no Self or Block spells", not core:canTeach(Spell:new("Self", {})) and not core:canTeach(Spell:new("Block", {})))
    check("nothing too complex", not core:canTeach(Spell:new("Bullet", {"Split", "Split", "Split", "Split", "Split",
        {"OnHit", Spell:new("Area", {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"})}})))
    core:teach("Damage bullet", shot)
    check("then it guards", automaton:isGuard() and core:can("guard"))
    check("its spells dont dig", (function() step(1) return automaton.combatStats.digCap == 0 end)())
    check("players' spells pass it", Players.spares(player, automaton) and Players.spares(automaton, player) and not Players.spares({}, automaton))

    -- A fight: zombies on every floor, it finds and kills them, for its owner
    local xp, level = player.xp, player.level
    local foes = {zombie(8, 14), zombie(20, 8), zombie(12, 4)}
    local floated = 0
    local spent = step(60 * 90, function()
        automaton.hpBar.currentHP = automaton.hpBar.maxHP     -- Whether it finds them, not whether it wins without armor
        if automaton.casting ~= nil and not automaton.grounded and (automaton.knocked or 0) <= 0 then floated = floated + 1 end
        for i, foe in ipairs(foes) do if not foe:isDead() then return false end end
        return true
    end)
    check("it kills zombies on three floors", spent ~= nil, #map.enemies.enemies)
    check("its owner gets the XP", player.xp ~= xp or player.level ~= level)
    check("it never casts from the air", floated == 0, floated)
    check("half its owner's level", core.level == 5 and automaton.level == 5)
    check("it is never stranded", automaton.rescues == 0, automaton.rescues)

    -- One it cant get at, in a closed hole nearer to it, doesnt keep it from those that come in
    do
        local tx, ty = core:tilePos()
        for dx = -1, 1 do
            for dy = 2, 4 do
                local mx, my = core.mx + dx, core.my - dy
                map:set(mx, my, (dx ~= 0 or dy == 4) and map:newBlock("Stone", mx, my) or nil)
            end
        end
        local hidden = zombie(tx - left, ty - top + 4)
        local others = {{4, 8}, {18, 14}, {0, 14}, {25, 14}, {15, 4}}     -- The last one from another floor
        for i, place in ipairs(others) do
            local other = zombie(place[1], place[2])
            local x, y = other.body:getPosition()
            step(1)
            local hit = step(60 * 15, function()
                hidden.body:setPosition((tx + 0.5) * TILE_SIZE, (ty + 4) * TILE_SIZE - PLAYER_HEIGHT / 2)
                hidden.body:setLinearVelocity(0, 0)
                other.body:setPosition(x, y)
                other.body:setLinearVelocity(0, 0)
                automaton.hpBar.currentHP, automaton.manaBar.currentMana = automaton.hpBar.maxHP, automaton.manaBar.maxMana
                return other:isDead() or other.hpBar.currentHP < other.hpBar.maxHP - 5
            end)
            check("it goes for one at " .. place[1] .. ", " .. place[2] .. " with another out of reach", hit ~= nil, automaton.enemy == hidden)
            if not other:isDead() then
                other:destroy()
            end
            step(2)
        end
        hidden:destroy()
        step(2)
    end

    -- Its owner's network fills its mana
    local mx, my = core.mx + 2, core.my + 3
    local ManaNetwork = require "world_utils.manaNetwork"
    automaton.manaBar.currentMana = 0
    local battery = map:newBlock("ManaBattery", mx, my)
    map:set(mx, my, battery)
    battery.mana, battery.networkOwner = 50, player.name
    ManaNetwork.update(1 / 60)
    core:feed(1)
    check("its owner's network fills its mana", automaton.manaBar.currentMana == AUTOMATON_MANA_FILL and math.abs(battery.mana - (50 - AUTOMATON_MANA_FILL)) < 0.1,
        automaton.manaBar.currentMana .. " " .. battery.mana)
    map:set(mx, my, nil)

    -- Enemies come for it, hurt it, and it falls and comes back
    player.body:setPosition((left + 27) * TILE_SIZE, (top + 4) * TILE_SIZE - player.height / 2 - 1)
    local hx, hy = automaton.body:getWorldCenter()
    local brute = zombie(0, 0, 30)
    brute.body:setPosition(hx, hy)
    brute.retargetAt = 0
    check("enemies go for the nearest", brute:foe() == automaton)
    step(5)
    check("a touch hurts it", automaton.hpBar.currentHP < automaton.hpBar.maxHP)
    automaton:damage(1e6, nil, nil, brute)
    check("it can fall", automaton:isDead() and brute:foe() == player)
    brute:destroy()
    step(60 * 3)
    check("its body goes", core.automaton == nil and #map.automatons.list == 0 and core.reform ~= nil)
    step(60 * AUTOMATON_REFORM)
    check("its core makes it again", core.automaton ~= nil and core.automaton:isGuard() and #core.automaton.spells == 1)

    -- A laser is held on its enemy
    do
        local tx, ty = core:tilePos()
        for i = #map.enemies.enemies, 1, -1 do map.enemies.enemies[i]:destroy() end
        while #core.spells > 0 do core:forget(1) end
        core:teach("Beam", Spell:new("Laser", {"Damage", "Damage"}))
        step(300)
        local guard, foe = core.automaton, zombie(tx - left + 2, ty - top + 1)
        step(1)
        local fx, fy = foe.body:getPosition()
        local function hold()
            foe.body:setPosition(fx, fy)
            foe.body:setLinearVelocity(0, 0)
            guard.push = function() end      -- The enemy's hits dont throw it off
            foe.hpBar.currentHP, guard.hpBar.currentHP = foe.hpBar.maxHP, guard.hpBar.maxHP
        end
        check("a guard holds its laser", step(900, function() hold() return guard.channel ~= nil end) ~= nil)
        local lit = guard.channel[1]
        check("a held laser starts weak", lit.heat < LASER_COLD + 0.1 and near(lit:damageFor(foe), lit.damage * lit.heat), lit.heat)
        check("but digs at full strength", near(lit:damageFor({type = "Block"}), lit.damage * lit.terrainDamage))
        local other, first, warm = zombie(tx - left + 4, ty - top + 1), lit.heat, nil
        step(math.ceil(LASER_WARM_TIME * 60) + 2, function()
            hold()
            if lit.held then warm = lit.heat end
        end)
        check("and warms up while it is held", warm ~= nil and warm > 0.95 and warm > first, warm)
        other:destroy()
        step(600, function() hold() return guard.channel ~= nil end)
        local mana, longest, now, moved = guard.manaBar.currentMana, 0, 0, 0
        step(120, function()
            hold()
            now = guard.channel ~= nil and guard.channel[1].held and now + 1 or 0
            longest = math.max(longest, now)
            if guard.channel ~= nil and guard.move ~= nil then moved = moved + 1 end
        end)
        check("and keeps it on", longest >= 90, longest)
        check("standing still", moved == 0, moved)
        check("for mana", guard.manaBar.currentMana < mana - 5, guard.manaBar.currentMana)
        step(600, function() hold() guard.manaBar.currentMana = guard.manaBar.maxMana return guard.channel ~= nil end)
        check("joined players see its arms up", guard:netState().aim ~= nil)
        step(1)
        local held = guard.channel and guard.channel[1]
        local gx, gy = guard.body:getWorldCenter()
        check("the beam comes out of its hands", held ~= nil and distance(held.x, held.y, gx, gy) < TILE_SIZE * 1.6,
            held and distance(held.x, held.y, gx, gy) / TILE_SIZE)
        local beam = guard.channel and guard.channel[1]
        foe:destroy()
        step(30)
        check("it lets go when the enemy is gone", guard.channel == nil and beam ~= nil and not beam.held)
        guard.manaBar.currentMana = 1
        guard.sees = true
        check("without mana it doesnt start one", not guard:canReach(core.spells[1].spell, guard))
        guard.manaBar.currentMana = guard.manaBar.maxMana
        core:forget(1)
        core:teach("Damage bullet", shot)
        step(1)
    end

    -- Gear
    core.equipment.chest = {item = "IronChestplate", count = 1}
    core:changed()
    step(1)
    check("its armor counts", core.automaton.combatStats.defense > 0)
    check("a dressed core holds", core:hasContents() and (function() core.controller:damage(1e6, 1e6) return map:peek(core.controller.mx, core.controller.my) == core.controller end)())
    check("trinkets dont fit", not core:canWear("chest", {item = "Torch", count = 1}))

    -- Saved, and changed from a joined computer
    local again = savedCore(core)
    check("saved with what it was given", #again.spells == 1 and again.spells[1].name == "Damage bullet" and again.equipment.chest
        and ScreenSync.same(ScreenSync.contentsOf(again.controller), ScreenSync.contentsOf(core.controller)))
    check("a joined player makes it forget", screenChanges(player, core, function(data) data.spells = {} end)
        and #core.spells == 0 and not core.automaton:isGuard())
    check("bad data doesnt break it", pcall(again.load, again, {spells = {3, {spell = 4}, {spell = {}}}, equipment = 7}))

    -- One spell each: another one takes its place, and the job with it
    core:teach("Damage bullet", shot)
    check("a guard takes another spell", core:canTeach(Spell:new("Area", {"Grow"})) == true)
    core:teach("Grow", Spell:new("Area", {"Grow"}))
    check("in the place of the one it knew", #core.spells == 1 and core.spells[1].name == "Grow" and not core.automaton:isGuard())

    -- Its copy on a joined computer
    core:teach("Damage bullet", shot)
    local original = core.automaton
    original.body:setPosition(player.body:getPosition())
    local snapshot = EntitySync.snapshotFor(player)
    map.automatons:remove(original)
    snapshot.n = 1
    EntitySync.reset()
    EntitySync.apply(snapshot)
    local copy = map.automatons.list[1]
    check("joined players see its gear", copy ~= nil and copy:isGuard() and copy.equipment.chest and copy.level == original.level)
    check("and it draws", pcall(function() EntitySync.clientStep(1 / 60) copy:draw() end))
    EntitySync.apply({n = 2, enemies = {}, drops = {}})
    EntitySync.reset()
    map.automatons:add(original)
    currentWorld, game_state = world, state
    initVars()
end



function Tests.farming()
    section = "farming"
    -- Crops(see blocks/cropBlock) and what spells do to them(see magic/tending)
    local Spell = require "magic.spell"
    local Building = require "world_utils.building"
    local FloraBlock = require "blocks.floraBlock"
    local Inventories = require "items.inventories"
    local Players = require "entities.players"
    local world = currentWorld
    initVars()
    map:emptyMap()
    love.math.setRandomSeed(11)
    local player = Players.localPlayer
    player.body:setPosition(0, 0)
    map.time = 1000
    local mx, my = map.center.x + 5, map.center.y + 1
    for i = 0, 9 do map:set(mx + i, my - 1, map:newBlock("Dirt", mx + i, my - 1)) end
    for i = -6, 16 do
        for j = 0, 2 do map:set(mx + i, my + j, nil) end      -- Room to cast along it
    end
    local function plant(name, i, grown)
        local crop = map:newBlock(name, mx + i, my)
        map:set(mx + i, my, crop)
        crop.grown, crop.at = (grown or 0) * crop.crop.time, map.time
        return crop
    end
    local function dropped(name)
        local sum = 0
        for i, drops in ipairs({map.drops.list, map.drops.queue}) do
            for j, drop in ipairs(drops) do
                if drop.item == name then sum = sum + drop.count end
            end
        end
        return sum
    end

    -- Every crop is whole: its items, tiles and changes exist
    local wrong = {}
    for name, crop in pairs(CROP_REGISTRY) do
        for i, item in ipairs({crop.seeds, crop.gives}) do
            if ITEM_REGISTRY[item] == nil then table.insert(wrong, item) end
        end
        for element, item in pairs(crop.changes or {}) do
            if ITEM_REGISTRY[item] == nil or RUNE_REGISTRY[element] == nil then table.insert(wrong, element .. " " .. item) end
        end
        for i = 1, CROP_STAGES do
            if BLOCK_TILES[crop.tile .. i] == nil then table.insert(wrong, crop.tile .. i) end
        end
        if (crop.tree == nil and BLOCK_TILES[crop.tile .. "Fruit"] == nil) or ITEM_REGISTRY[crop.seeds].block ~= crop.block then table.insert(wrong, name) end
    end
    check("every crop is whole", #wrong == 0, table.concat(wrong, ", "))

    -- Growing with the clock
    local wheat = plant("WheatCrop", 0)
    local ripe = wheat.crop.time
    check("a seedling isnt ripe", not wheat:isRipe() and wheat:stage() == 1)
    map.time = map.time + ripe * 0.5
    check("it grows while nothing runs", wheat:stage() == 2 and math.abs(wheat:timeLeft() - ripe * 0.5) < 0.01, wheat:timeLeft())
    local left = wheat:timeLeft()
    wheat:quicken(3)
    check("quickened it is ripe sooner", math.abs(left - wheat:timeLeft() - 2 * CROP_QUICK_TIME) < 0.01, left - wheat:timeLeft())
    map.time = map.time + CROP_QUICK_TIME + 10
    check("for its time only", math.abs(wheat:growth() - (ripe * 0.5 + 3 * CROP_QUICK_TIME + 10)) < 0.01 and wheat:quickLeft() == 0, wheat:growth())
    for i = 1, 50 do wheat:quicken(3) end
    check("many hits dont add up", math.abs(wheat:growth() - (ripe * 0.5 + 3 * CROP_QUICK_TIME + 10)) < 0.01 and wheat:quickLeft() == CROP_QUICK_TIME)
    local again = map:newBlock("WheatCrop", mx, my)
    again:load(wheat:saveData())
    check("saved as it was", math.abs(again:growth() - wheat:growth()) < 0.01 and again:quickLeft() == wheat:quickLeft() and again:hasOwnState())
    check("bad data doesnt break it", pcall(function()
        again:load({hpBar = {currentHP = 1, maxHP = 1, regen = 0}, grown = "x", at = {}, quick = -5, changed = "Fire"})
        return again:stage() + #again:tooltip()
    end) and again.changed == false)

    -- Spells
    local function cast(form, runes, i, from)
        local crop = map:peek(mx + i, my)
        player.manaBar.maxMana, player.manaBar.currentMana = 1000, 1000
        local x, y = crop.x + crop.width / 2 - (from or 3) * TILE_SIZE, crop.y + crop.height / 2
        Spell:new(form, runes):shoot(player, x, y, 1, 0, true)
        for step = 1, 60 do
            p_world:update(1 / 60)
            spells:update(1 / 60)
        end
        for k = #spells.spells, 1, -1 do spells:destroy(spells.spells[k]) end
    end
    for k, form in ipairs({"Bullet", "Area", "Laser"}) do
        for i = 0, 9 do map:set(mx + i, my, nil) end
        local young, old = plant("WheatCrop", 2, 0.3), plant("WheatCrop", 3, 1)
        local before = dropped("Wheat")
        cast(form, {"Harvest"}, 3, form == "Area" and 1 or 4)
        check(form .. " harvests the ripe one only", dropped("Wheat") > before and not old:isRipe() and map:peek(mx + 3, my) == old
            and math.abs(young:growth() / ripe - 0.3) < 0.05, dropped("Wheat") - before .. " " .. young:growth() / ripe)
        cast(form, {"Grow"}, 3, form == "Area" and 1 or 4)
        check(form .. " quickens", (form == "Bullet" and young or old):quickLeft() > 0)
    end
    for i = 0, 9 do map:set(mx + i, my, nil) end
    local row = {plant("WheatCrop", 1, 1), plant("WheatCrop", 2, 1), plant("WheatCrop", 3, 1)}
    cast("Bullet", {"Harvest"}, 1)
    check("a bullet harvests one", not row[1]:isRipe() and row[2]:isRipe() and row[3]:isRipe())
    cast("Bullet", {"Harvest", "Pierce"}, 1)
    check("past the ones that dont need it, more with Pierce", not row[2]:isRipe() and not row[3]:isRipe())
    local both = plant("WheatCrop", 5, 1)
    cast("Area", {"Harvest", "Grow"}, 5, 1)
    check("Harvest and Grow together quicken the new one", not both:isRipe() and both:quickLeft() > 0)

    -- Elements
    local pepper = plant("PepperCrop", 6, 0.5)
    cast("Bullet", {"Damage", "Fire"}, 6, 0.8)
    check("a player's fire makes a fire pepper", pepper.changed == "Fire" and pepper:produce() == "FirePepper", tostring(pepper.changed))
    check("and a fight never hurts it", map:peek(mx + 6, my) == pepper)
    local Tending = require "magic.tending"
    check("an enemy's doesnt", Tending.of({grow = 0, harvest = 0}, {}, {"Frost"}) == nil and Tending.of({grow = 1, harvest = 0}, {}, {"Frost"}) ~= nil)
    pepper:tend({grow = 0, harvest = 0, elements = {"Fire", "Frost"}})
    check("two elements dont flip it", pepper.changed == "Fire")
    pepper.grown = pepper.crop.time
    pepper:tend({grow = 0, harvest = 0, elements = {"Frost"}})
    check("a ripe one stays what it is", pepper.changed == "Fire")
    pepper:tend({grow = 0, harvest = 1})
    check("the one planted again is plain", dropped("FirePepper") > 0 and pepper.changed == false and not pepper:isRipe())

    -- By hand
    local old = plant("ManarootCrop", 7, 1)
    old:interact(player)
    check("picked by hand it gives its seeds back", Inventories.count(player.inventory, "Manaroot") > 0
        and Inventories.count(player.inventory, "ManarootSeeds") > 0 and map:peek(mx + 7, my) == nil)
    local young = plant("ManarootCrop", 7, 0.4)
    young:interact(player)
    check("not before it is ripe", map:peek(mx + 7, my) == young)
    map:set(mx + 7, my - 1, nil)
    require("blocks.block").fallFrom(mx + 7, my - 1)
    check("it needs its soil", map:peek(mx + 7, my) == nil)
    player.inventory.slots[1], player.hotbarSlot = {item = "WheatSeeds", count = 2}, 1
    player.body:setPosition((mx - map.center.x - 1 + 6) * TILE_SIZE, (map.center.y + 1 - my - 1) * TILE_SIZE)
    local function at(i) return (mx + i - map.center.x - 1 + 0.5) * TILE_SIZE, (map.center.y + 1 - my + 0.5) * TILE_SIZE end
    map:set(mx + 8, my, nil)
    Building.place(player, at(7))
    Building.place(player, at(8))
    check("a player plants seeds on soil only", map:peek(mx + 7, my) == nil and map:peek(mx + 8, my) ~= nil
        and map:peek(mx + 8, my).name == "WheatCrop" and player.inventory.slots[1].count == 1)
    check("and is only planted on it", BLOCK_REGISTRY.WheatCrop.placeProblem(mx + 7, my, BLOCK_REGISTRY.WheatCrop) ~= nil
        and BLOCK_REGISTRY.WheatCrop.placeProblem(mx + 8, my, BLOCK_REGISTRY.WheatCrop) == nil)

    -- Seeds come from wild plants
    local found, grass = {}, map:newBlock("TallGrass", mx + 8, my)
    for i = 1, 1000 do
        local item = grass:dropItem() or "nothing"
        found[item] = (found[item] or 0) + 1
    end
    check("wild grass holds seeds now and then", (found.WheatSeeds or 0) > 80 and (found.WheatSeeds or 0) < 170 and (found.PepperSeeds or 0) > 40
        and (found.ManarootSeeds or 0) > 20 and (found[require("blocks.block").dropItem(grass) or "nothing"] or 0) > 500)
    check("every crop's seeds are found somewhere", (function()
        for name, crop in pairs(CROP_REGISTRY) do
            local any = false
            for plantName in pairs(crop.wild or {}) do any = any or BLOCK_REGISTRY[plantName] ~= nil end
            if not any then return false end
        end
        return true
    end)())
    check("it all draws", pcall(function()
        for name in pairs(CROP_REGISTRY) do
            for i = 0, 4 do
                local crop = plant(CROP_REGISTRY[name].block, 8, i / 4)
                crop:quicken(3)
                crop:draw()
                crop:drawGlow()
                crop:tooltip()
            end
        end
    end))
    currentWorld = world
    initVars()
end



function Tests.trees()
    section = "trees"
    -- Saplings and the trees they become(see blocks/saplingBlock, world_utils/flora)
    local Flora = require "world_utils.flora"
    local Building = require "world_utils.building"
    local Block = require "blocks.block"
    local Inventories = require "items.inventories"
    local Players = require "entities.players"
    local world = currentWorld
    initVars()
    map:emptyMap()
    love.math.setRandomSeed(5)
    map.time = 5000
    local player = Players.localPlayer
    local mx, my = map.center.x + 20, map.center.y + 30
    local function ground(name)
        for i = -12, 24 do
            for j = 0, 12 do map:set(mx + i, my + j, nil) end
            map:set(mx + i, my - 1, map:newBlock(name or "Dirt", mx + i, my - 1))
        end
        map.drops:clear()
    end
    local function plant(name, i, grown)
        local sapling = map:newBlock(name, mx + i, my)
        map:set(mx + i, my, sapling)
        sapling.grown, sapling.at = grown * sapling.crop.time, map.time
        return sapling
    end
    local function count(name, i)
        -- Parts of a tree around a column
        local n = 0
        for dx = -2, 2 do
            for j = 0, 12 do
                local block = map:peek(mx + i + dx, my + j)
                if block ~= nil and block.name == name then n = n + 1 end
            end
        end
        return n
    end
    local function dropped(name)
        local sum = 0
        for i, drops in ipairs({map.drops.list, map.drops.queue}) do
            for j, drop in ipairs(drops) do
                if drop.item == name then sum = sum + drop.count end
            end
        end
        return sum
    end
    local cut = {grow = 0, harvest = 1}

    -- Every kind grows into its tree, and comes down for its wood
    for name, crop in pairs(CROP_REGISTRY) do
        if crop.tree ~= nil then
            local species = Flora.SPECIES[crop.tree]
            local least, most, seeds, whole, again = 99, 0, 0, true, true
            for i = 1, 40 do
                ground()
                local sapling = plant(crop.block, 0, 1)
                sapling:update(2)
                local base = map:peek(mx, my)
                whole = whole and base ~= nil and base.name == species.trunk and count(species.leaves, 0) > 5 and Flora.isBase(map, base)
                local top = nil
                for dx = -2, 2 do
                    for j = 1, 12 do
                        local block = map:peek(mx + dx, my + j)
                        if block ~= nil and block.name == species.leaves then top = block end
                    end
                end
                top:tend(cut, player)
                least, most = math.min(least, dropped(crop.gives)), math.max(most, dropped(crop.gives))
                seeds = seeds + dropped(crop.seeds)
                local left = map:peek(mx, my)
                again = again and left ~= nil and left.name == crop.block and left:growth() == 0 and count(species.leaves, 0) + count(species.trunk, 0) == 0
            end
            check(name .. " grows into its tree", whole)
            check(name .. ": a leaf is enough to cut it all, and it is planted again", again)
            check(name .. " gives the wood it says", least == crop.count[1] and most == crop.count[2], least .. " to " .. most)
            check(name .. " gives a sapling now and then", seeds >= 3 and seeds <= 20, seeds)
        end
    end

    -- Growing
    ground()
    local sapling = plant("OakSapling", 0, 0.5)
    sapling:update(2)
    check("not before its time", map:peek(mx, my) == sapling and not sapling:isRipe())
    check("a sapling isnt cut", not sapling:wants(cut) and sapling:wants({grow = 1, harvest = 0}))
    sapling:tend({grow = 1, harvest = 0}, player)
    check("Grow quickens it", sapling:quickLeft() == CROP_QUICK_TIME)
    sapling = plant("OakSapling", 0, 1)
    map:set(mx, my + 2, map:newBlock("Stone", mx, my + 2))
    sapling:update(2)
    check("it waits for room", map:peek(mx, my) == sapling and sapling:tooltip():find("No room") ~= nil)
    map:set(mx, my + 2, nil)
    map:set(mx + 1, my + 4, map:newBlock("Stone", mx + 1, my + 4))
    sapling:update(2)
    check("leaves go around what is there", map:peek(mx, my).name == "OakLog" and map:peek(mx + 1, my + 4).name == "Stone")
    local parts, kept = count("OakLeaves", 0), map:peek(mx, my)
    kept:tend({grow = 1, harvest = 0}, player)
    check("Grow does nothing to a tree", not kept:wants({grow = 1, harvest = 0}) and count("OakLeaves", 0) == parts)
    kept:tend({grow = 1, harvest = 1}, player)
    check("Harvest and Grow quicken the new sapling", map:peek(mx, my).name == "OakSapling" and map:peek(mx, my):quickLeft() > 0)

    -- Planted next to each other as close as allowed, one comes down without the other
    ground()
    local class = BLOCK_REGISTRY.OakSapling
    plant("OakSapling", 0, 1):update(2)
    check("no closer than their canopies", class.placeProblem(mx + TREE_SPACE - 1, my, class) ~= nil and class.placeProblem(mx + TREE_SPACE, my, class) == nil)
    plant("OakSapling", TREE_SPACE, 1):update(2)
    local other = count("OakLeaves", TREE_SPACE)
    map:peek(mx, my):tend(cut, player)
    check("a neighbour keeps its leaves", count("OakLeaves", TREE_SPACE) == other and map:peek(mx + TREE_SPACE, my).name == "OakLog", count("OakLeaves", TREE_SPACE) .. " of " .. other)
    check("saplings keep the distance too", class.placeProblem(mx - 3, my, class) ~= nil)

    -- Its ground dug away it falls like a wild one, with acorns in its leaves
    ground()
    local acorns = 0
    for i = 1, 60 do
        plant("OakSapling", 10, 1):update(2)
        map:set(mx + 10, my - 1, nil)
        Block.fallFrom(mx + 10, my - 1)
        map:set(mx + 10, my - 1, map:newBlock("Dirt", mx + 10, my - 1))
    end
    acorns = dropped("Acorn") / 60
    check("a felled tree drops about one acorn", acorns > 0.6 and acorns < 1.7, acorns)
    check("and nothing of it is left", count("OakLeaves", 10) + count("OakLog", 10) == 0)

    -- Where they grow
    ground("Snow")
    local pine = BLOCK_REGISTRY.PineSapling
    check("pines grow on snow, oaks dont", pine.placeProblem(mx, my, pine) == nil and class.placeProblem(mx, my, class) ~= nil)
    ground("Stone")
    map:set(mx, my, map:newBlock("OakLog", mx, my))
    map:peek(mx, my):tend(cut, player)
    check("a tree on ground it couldnt be planted on is only cut", map:peek(mx, my) == nil and dropped("OakWood") >= 1)
    ground()
    map:set(mx, my, map:newBlock("Reeds", mx, my))
    check("plants arent trees", not map:peek(mx, my):wants(cut))
    map:set(mx, my, nil)
    local pack = plant("WillowSapling", 0, 0.3)
    local copy = map:newBlock("WillowSapling", mx, my)
    copy:load(pack:saveData())
    check("a sapling is saved", math.abs(copy:growth() - pack:growth()) < 0.01 and copy:hasOwnState())
    check("it draws", pcall(function() pack:draw() pack:tooltip() end))
    currentWorld = world
    initVars()
end


function Tests.meals()
    section = "meals"
    local Meals = require "items.meals"
    local Inventories = require "items.inventories"
    local PlayerInput = require "entities.playerInput"
    local Players = require "entities.players"
    initVars()
    map:emptyMap()
    map.time = 500
    local player = Players.localPlayer
    local function refresh() player.combatStats, player.statsDirty = require("components.stats.combatStats")(player), false end
    local meals, cooked, wrong = 0, {}, {}
    for i, recipe in ipairs(RECIPE_REGISTRY) do
        cooked[recipe.output] = recipe.station
        for j, input in ipairs(recipe.inputs) do
            if input.item ~= nil and ITEM_REGISTRY[input.item] == nil then table.insert(wrong, input.item) end
        end
    end
    for name, item in pairs(ITEM_REGISTRY) do
        if item.meal ~= nil then
            meals = meals + 1
            if cooked[name] ~= "CookingPot" then table.insert(wrong, name) end
        end
    end
    check("every meal is cooked from things there are", meals >= 7 and #wrong == 0 and cooked.CookingPot ~= nil, table.concat(wrong, ", "))

    player.inventory.slots[1] = {item = "Bread", count = 2}
    player.inventory.slots[2] = {item = "ManaStew", count = 2}
    player.hotbarSlot = 1
    refresh()
    local defense, regen = player.combatStats.defense, player.manaBar.regen
    local function press(down) PlayerInput.apply(player, {place = down, aimX = 0, aimY = 0}, 1 / 60) end
    press(true)
    check("the stats are due", player.statsDirty == true)
    press(true)
    check("a press eats one", player.inventory.slots[1].count == 1 and player.meal ~= nil, player.inventory.slots[1] and player.inventory.slots[1].count)
    refresh()
    check("it works like gear", player.combatStats.defense == defense + 3, player.combatStats.defense - defense)
    player.hpBar.currentHP = 10
    for i = 1, 60 * 20 do
        map.time = map.time + 1 / 60
        Meals.update(player, 1 / 60)
    end
    check("and heals", math.abs(player.hpBar.currentHP - 40) < 0.5, player.hpBar.currentHP)
    press(false)
    player.hotbarSlot = 2
    press(true)
    check("still full", player.meal.item == "Bread" and player.inventory.slots[2].count == 2)
    map.time = map.time + MEAL_FULL
    press(false)
    press(true)
    refresh()
    check("a new meal takes the old one's place", player.meal.item == "ManaStew" and player.combatStats.defense == defense)

    -- Saved, and told to a joined player
    check("saved", Meals.clean(player.meal).ends == player.meal.ends and Meals.clean({item = 3}) == nil and Meals.clean("x") == nil)
    local data = savePlayer(player)
    local kept = player.meal
    player:load(data)
    check("and loaded with the player", player.meal ~= nil and player.meal.ends == kept.ends and Meals.of(player) ~= nil)
    map.time = map.time + 301
    Meals.update(player, 1 / 60)
    check("it ends", player.meal == nil and player.statsDirty)
    initVars()
end


function Tests.alchemy()
    section = "alchemy"
    local Potions = require "items.potions"
    local Inventories = require "items.inventories"
    local PlayerInput = require "entities.playerInput"
    local Players = require "entities.players"
    local Spell = require "magic.spell"
    local Tending = require "magic.tending"
    local ScreenSync = require "network.screenSync"
    local StateSync = require "network.stateSync"
    initVars()
    map:emptyMap()
    map.time = 500
    local player = Players.localPlayer
    local function refresh() player.combatStats, player.statsDirty = require("components.stats.combatStats")(player), false end

    -- Every potion can be told apart by what it takes, and has its three versions
    local wrong = {}
    for i, kind in ipairs(Potions.LIST) do
        local stacks = {}
        for j, input in ipairs(kind.inputs) do
            if ITEM_REGISTRY[input.item] == nil then table.insert(wrong, input.item) end
            stacks[#kind.inputs + 1 - j] = {item = input.item, count = input.count}
        end
        if #kind.inputs > 3 or Potions.match(stacks) ~= kind then table.insert(wrong, kind.name) end
        stacks[1].count = stacks[1].count - 1
        if Potions.match(stacks) ~= nil then table.insert(wrong, kind.name .. " too cheap") end
        for j, version in ipairs({"", "Strong", "Lasting"}) do      -- And the strongest
            local item = ITEM_REGISTRY[version .. kind.name]
            if item == nil or item.potion.kind ~= kind.name or ITEM_QUADS ~= nil and ITEM_QUADS[item.icon] == nil then table.insert(wrong, version .. kind.name) end
        end
    end
    check("six potions, each from its own things", #Potions.LIST >= 6 and #wrong == 0, table.concat(wrong, ", "))
    local function version(slots, ...)
        local name, rank, bottles = Potions.version(Potions.runesOf(Spell:new("Bullet", {...})), slots)
        return name .. rank .. "x" .. bottles
    end
    check("slots by level", Potions.slots(1) == 1 and Potions.slots(9) == 1 and Potions.slots(10) == 2 and Potions.slots(49) == 5 and Potions.slots(MAX_LEVEL) == SPELL_SLOTS
        and Potions.nextSlot(1) == 10 and Potions.nextSlot(10) == 20 and Potions.nextSlot(49) == 50 and Potions.nextSlot(50) == nil)
    check("one Damage is strong", version(1, "Damage") == "Strong1x2", version(1, "Damage"))
    check("more than fit dont count", version(1, "Damage", "Damage", "Size") == "Strong1x2" and version(3, "Damage", "Damage", "Size") == "Strong2x3")
    check("the most runes win", version(9, "Damage", "Damage", "Decelerate", "Decelerate", "Decelerate") == "Lasting3x2")
    check("Size makes more, up to a limit", version(9, "Size", "Size", "Size", "Size", "Size") == "0x5" and version(1, "Size", "Size") == "0x3")
    local function heal(name) return ITEM_REGISTRY[name].potion.heal end
    check("every rune multiplies the last", heal("StrongHealingPotion") == 50 and heal("StrongHealingPotion2") == 63 and heal("StrongHealingPotion6") == 153, heal("StrongHealingPotion6"))
    check("a slow one gives more", heal("LastingHealingPotion2") == 94 and ITEM_REGISTRY.LastingFuryPotion3.potion.time == 39)

    -- Brewing: a real bullet, a real area, an enemy's
    local x, y = player.body:getWorldCenter()
    local tx, ty = math.floor(x / TILE_SIZE) + 3, math.floor(y / TILE_SIZE)
    local pot = BLOCK_REGISTRY.Cauldron:new(tx * TILE_SIZE, ty * TILE_SIZE, TILE_SIZE, TILE_SIZE)
    map:insert(pot)
    pot = map:blockAt(tx * TILE_SIZE + 1, ty * TILE_SIZE + 1)
    check("it stands there", pot ~= nil and pot.name == "Cauldron" and not pot.solid)
    local cx, cy = pot.x + TILE_SIZE / 2, pot.y + TILE_SIZE / 2
    player.manaBar.maxMana, player.manaBar.currentMana = 1000, 1000
    refresh()
    local function fill(...)
        pot.inputs = {false, false, false}
        for i, each in ipairs({...}) do pot.inputs[i] = {item = each[1], count = each[2]} end
    end
    local function run(seconds) for i = 1, seconds * 60 do p_world:update(1 / 60) spells:update(1 / 60) map.time = map.time + 1 / 60 end end
    fill({"Wheat", 7}, {"RottenFlesh", 5})
    pot:look()
    check("it shows what it will be", pot.shown == "HealingPotion")
    player.level = 10
    Spell:new("Bullet", {"Dig"}):shoot(player, cx - TILE_SIZE * 2, cy, 1, 0, true)
    run(1)
    check("a bullet brews it", pot.output and pot.output.item == "HealingPotion" and pot.output.count == 2, pot.output and pot.output.item .. pot.output.count)
    check("it takes what it needs", pot.inputs[1] and pot.inputs[1].count == 4 and pot.inputs[2] == false, pot.inputs[1] and pot.inputs[1].count)
    check("and one brew at a time", pot.brews == 1)
    fill({"Wheat", 3}, {"RottenFlesh", 5})
    Spell:new("Area", {"Damage", "Damage"}):shoot(player, cx, cy, 1, 0, true)
    run(2)
    check("another kind waits until its bottles are out", pot.output.item == "HealingPotion" and pot.output.count == 2 and pot.inputs[1].count == 3)
    pot.output = false
    Spell:new("Area", {"Damage", "Damage"}):shoot(player, cx, cy, 1, 0, true)
    run(2)
    check("an area brews a strong one", pot.output and pot.output.item == "StrongHealingPotion2", pot.output and pot.output.item)
    pot.output = false
    fill({"Wheat", 3}, {"RottenFlesh", 5})
    pot:tend(Tending.of({grow = 1}, {}, nil, Spell:new("Bullet", {"Grow"})))
    check("only a player's spell does", pot.output == false and Tending.of({}, {}, nil, Spell:new("Bullet", {})) == nil)
    fill({"Wheat", 3}, {"RottenFlesh", 5}, {"Stone", 1})
    check("a wrong mix makes nothing", pot:brew() == nil and pot:problem() == "These dont make a potion" and not pot:wants({brew = {runes = {}, slots = 1}}))
    pot:tend({brew = {runes = {}, slots = 1}})
    check("and is kept", pot.inputs[1].count == 3 and pot.inputs[3].count == 1 and pot.output == false)

    -- Crops dont mind plain spells
    local plant = BLOCK_REGISTRY.PepperCrop:new(0, 0, TILE_SIZE, TILE_SIZE)
    check("plain spells fly past crops", not plant:wants(Tending.of({}, player, nil, Spell:new("Bullet", {"Damage"}))))

    -- Saved, and through a joined player's screen
    fill({"Bone", 6}, {"Stone", 12})
    pot.output = {item = "FuryPotion", count = 3}
    local copy = BLOCK_REGISTRY.Cauldron:new(pot.x, pot.y, TILE_SIZE, TILE_SIZE)
    copy:load(pot:saveData())
    check("saved with what is in it", copy.inputs[2].count == 12 and copy.inputs[3] == false and copy.output.item == "FuryPotion" and copy.shown == "StoneSkinPotion")
    copy.inputs[1], copy.output = false, false
    ScreenSync.applyContents(pot, ScreenSync.contentsOf(copy))
    check("a joined player's screen changes it", pot.inputs[1] == false and pot.output == false and pot.inputs[2].count == 12)
    check("it holds together while full", pot:hasContents() and pot:hasOwnState())
    local panel = require("ui.cauldronPanel"):new({owner = player})
    for i = 1, player.inventory.size do player.inventory.slots[i] = false end
    Inventories.add(player.inventory, "RottenFlesh", 9)
    check("not without all of it", not panel:putIn(pot, Potions.KINDS.HealingPotion) and panel.hint:find("3 more") ~= nil, panel.hint)
    Inventories.add(player.inventory, "Wheat", 4)
    check("a click puts it in", panel:putIn(pot, Potions.KINDS.HealingPotion) and pot:brew() == Potions.KINDS.HealingPotion
        and Inventories.count(player.inventory, "RottenFlesh") == 4 and Inventories.count(player.inventory, "Wheat") == 1)
    check("what was in it comes back", Inventories.count(player.inventory, "Stone") == 12)

    -- Drinking
    for i = 1, player.inventory.size do player.inventory.slots[i] = false end
    local slots = player.inventory.slots
    slots[1], slots[2], slots[3] = {item = "HealingPotion", count = 2}, {item = "StoneSkinPotion", count = 2}, {item = "LastingManaPotion", count = 1}
    slots[4], slots[5] = {item = "LeapingPotion", count = 1}, {item = "StrongFuryPotion", count = 1}
    player.potion, player.meal, player.hotbarSlot = nil, nil, 1
    local function press()
        PlayerInput.apply(player, {place = false, aimX = 0, aimY = 0}, 1 / 60)
        PlayerInput.apply(player, {place = true, aimX = 0, aimY = 0}, 1 / 60)
        refresh()
    end
    local function wait(seconds) for i = 1, seconds * 60 do map.time = map.time + 1 / 60 Potions.update(player, 1 / 60) end end
    player.hpBar.currentHP = player.hpBar.maxHP
    press()
    check("not at full health", slots[1].count == 2 and player.potion == nil)
    player.hpBar.currentHP = 10
    press()
    check("heals at once", player.hpBar.currentHP == 50 and slots[1].count == 1, player.hpBar.currentHP)
    player.hotbarSlot = 2
    press()
    check("they share one wait", slots[2].count == 2 and Potions.wait(player) > POTION_REST - 1)
    wait(POTION_REST + 1)
    local defense, speed, damage, jump = player.combatStats.defense, player.movement.maxSpeed, player.combatStats.spellDamage, player.movement.jumpHeight
    press()
    check("stone skin", math.abs(player.combatStats.defense - defense - 8) < 0.01 and math.abs(player.movement.maxSpeed / speed - 0.85) < 0.01)
    check("told to a joined player", StateSync.vitalsOf(player).potion.item == "StoneSkinPotion" and Potions.clean(StateSync.vitalsOf(player).potion).ready == player.potion.ready)
    local kept = player.potion
    player:load(savePlayer(player))
    check("and saved", player.potion.ends == kept.ends and player.potion.last == "StoneSkinPotion" and Potions.clean({item = 1}) == nil)
    wait(21)
    check("it ends, the wait goes on", Potions.of(player) == nil and player.statsDirty and Potions.wait(player) > 0)
    refresh()
    check("and leaves nothing", math.abs(player.combatStats.defense - defense) < 0.01 and math.abs(player.movement.maxSpeed / speed - 1) < 0.01)
    wait(POTION_REST + 1)
    check("then its forgotten", player.potion == nil)
    player.hotbarSlot = 3
    slots = player.inventory.slots
    player.manaBar.currentMana = 0
    player.manaBar.maxMana = 1000
    PlayerInput.apply(player, {place = false}, 1 / 60)
    PlayerInput.apply(player, {place = true, aimX = 0, aimY = 0}, 1 / 60)
    check("a lasting one takes its time", player.manaBar.currentMana < 2)
    wait(POTION_OVER + 1)
    check("but gives more", math.abs(player.manaBar.currentMana - 112) < 2, player.manaBar.currentMana)
    wait(POTION_REST + 1)
    player.hotbarSlot = 4
    press()
    check("jumps half again as high", math.abs((player.movement.jumpHeight / jump) ^ 2 - 1.5) < 0.01, (player.movement.jumpHeight / jump) ^ 2)
    wait(POTION_REST + 1)
    player.hotbarSlot = 5
    press()
    check("fury", math.abs(player.combatStats.spellDamage / damage - 1.3125) < 0.01, player.combatStats.spellDamage / damage)
    initVars()
end


function Tests.nightSight()
    section = "night sight"
    local Lighting = require "world_utils.lighting"
    local Players = require "entities.players"
    local Explored = require "world_utils.explored"
    initVars()
    map:emptyMap()
    -- A closed tunnel deep under ground with a player in it, and another one behind rock
    local player = Players.localPlayer
    local ground = 60
    local function rock(tx, ty)
        map:insert(BLOCK_REGISTRY.Stone:new(tx * TILE_SIZE, ty * TILE_SIZE, TILE_SIZE, TILE_SIZE))
    end
    for tx = -14, 14 do
        for ty = ground - 8, ground + 4 do
            if ty == ground or ty == ground - 5 then
                local mx, my = loveToMap(tx * TILE_SIZE, ty * TILE_SIZE)
                map:set(mx, my, nil)        -- There is rock down there already
            else
                rock(tx, ty)
            end
        end
    end
    player.body:setPosition(0.5 * TILE_SIZE, (ground + 0.5) * TILE_SIZE)
    game_cam:lookAt(0, ground * TILE_SIZE)
    local function light(tx, ty) local r, g, b = Lighting.at((tx + 0.5) * TILE_SIZE, (ty + 0.5) * TILE_SIZE) return math.max(r, g, b) end
    player.combatStats = require("components.stats.combatStats")(player)
    player.combatStats.perks = {}
    Lighting.update()
    local far, wall, other = light(12, ground), light(3, ground - 2), light(3, ground - 5)
    player.combatStats.perks = {nightSight = 1}
    Lighting.update()
    check("the tunnel is light far off", far < 0.25 and light(12, ground) > 0.4, far .. " " .. light(12, ground))
    check("not what is behind the rock", light(3, ground - 5) < other + 0.08, other .. " " .. light(3, ground - 5))
    local with = light(12, ground)
    player.combatStats.perks = {nightSight = 2}
    Lighting.update()
    check("nor with a strong one", light(3, ground - 5) < other + 0.08)
    check("a strong one is brighter", light(12, ground) > with)
    local start = love.timer.getTime()
    for i = 1, 20 do Lighting.update() end
    local slow = (love.timer.getTime() - start) / 20
    player.combatStats.perks = {}
    start = love.timer.getTime()
    for i = 1, 20 do Lighting.update() end
    print(string.format("  night sight: %.2f ms a frame, %.2f without", slow * 1000, (love.timer.getTime() - start) / 20 * 1000))
    initVars()
end


function Tests.automatonJobs()
    section = "automaton jobs"
    -- The order its owner wants an automaton's work done in(see entities/automatonCore jobs, entities/automatonWork)
    local AutomatonTest = require "tools.automatonTest"
    local Spell = require "magic.spell"
    local Orders = require "items.orders"
    local Inventories = require "items.inventories"
    local Simulation = require "world_utils.simulation"
    local Levels = require "components.stats.levels"
    local AutomatonCore = require "entities.automatonCore"
    local world, state = currentWorld, game_state
    local most = AUTOMATON_SPELLS
    AUTOMATON_SPELLS = 3       -- One of each here, so every job can go first(a spell with several runes unlocks as many)
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 11)

    local function names(core)
        local list = {}
        for i, job in ipairs(core.jobs) do list[i] = job.kind .. (job.on and "" or "-") end
        return table.concat(list, " ")
    end
    local core, crops, goods
    local function base(...)
        -- A new test base whose automaton has the jobs in that order, the rest turned off
        core = AutomatonTest.start(true)[1]
        crops, goods = {}, nil
        for i, crop in ipairs(Orders.places(core).crops) do
            if crop.isCrop and crop.crop.tree == nil then
                table.insert(crops, crop)
                crop.grown, crop.at = crop.crop.time, map.time
            end
        end
        for i, chest in ipairs(Orders.places(core).chests) do
            if Inventories.isEmpty(chest.inventory) then goods = chest end
        end
        core:teach("Damage", Spell:new("Bullet", {"Damage", "Damage"}))
        core:teach("Harvest", Spell:new("Area", {"Harvest"}))
        core:teach("Grow", Spell:new("Area", {"Grow"}))
        for i, make in ipairs(Orders.all()) do
            if make.output == "WoodenChest" then
                local order = Orders.new(make)
                order.keep = 1
                order.to = {x = goods.mx, y = goods.my}
                core.orders = {order}
            end
        end
        local jobs = {}
        for i, kind in ipairs({...}) do jobs[i] = {kind = kind, on = true} end
        for i, def in ipairs(AUTOMATON_JOB_LIST) do
            local kind = def.kind
            local has = false
            for j, job in ipairs(jobs) do has = has or job.kind == kind end
            if not has then table.insert(jobs, {kind = kind, on = false}) end
        end
        core.jobs = AutomatonCore.newJobs(jobs)
        core:changed()
    end
    local pinned = nil
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            if pinned ~= nil then pinned.body:setPosition(pinned.stayX, pinned.stayY) end       -- Its bullets push
            manageHitbox()
            p_world:update(1 / 60)
            map.time = map.time + 1 / 60
            Simulation.update(1 / 60)
            map.automatons:update()
            spells:update(1 / 60)
            if done ~= nil and done() then return i / 60 end
        end
    end
    local function ripe()
        local n = 0
        for i, crop in ipairs(crops) do n = n + (crop:isRipe() and 1 or 0) end
        return n
    end
    local function crafted() return Inventories.count(goods.inventory, "WoodenChest") >= 1 end

    -- The list itself
    base("guard", "harvest", "grow", "brew", "craft")
    check("a new core has them in the usual order", names(core) == "guard harvest grow brew craft")
    core:raise("craft")
    core:raise("craft")
    core:raise("craft")
    check("a job moves up", names(core) == "guard craft harvest grow brew" and core:rank("craft") == 2, names(core))
    core:raise("guard")
    check("the first stays first", names(core) == "guard craft harvest grow brew")
    core:turn("harvest", false)
    check("one turned off isnt done", not core:does("harvest") and core:can("harvest") and core:rank("harvest") == math.huge)
    local again = savedCore(core)
    check("the order is saved", names(again) == "guard craft harvest- grow brew", names(again))
    local other = AutomatonCore.new("IronAutomatonCore", core.controller, 2)
    other:raise("craft")
    check("jobs its automaton doesnt know are passed", names(other) == "craft guard harvest grow brew-", names(other))
    check("broken ones are mended", names({jobs = AutomatonCore.newJobs({{kind = "grow", on = false}, {kind = "x"}, 5, {kind = "grow"}})}) == "grow- guard harvest brew- craft"
        and names({jobs = AutomatonCore.newJobs("x")}) == "guard harvest grow brew- craft")
    local old = core:saveData()
    old.jobs = nil
    again:load(old)
    check("one without gets the usual order", names(again) == "guard harvest grow brew- craft")

    -- Work in the order it is told
    base("craft", "harvest")
    check("it crafts first", step(120, crafted) ~= nil and ripe() == #crops, ripe())
    check("then harvests", step(120, function() return ripe() == 0 end) ~= nil, ripe())
    base("harvest", "craft")
    local time = step(120, function() return ripe() == 0 end)
    check("the other way around it harvests first", time ~= nil and not crafted(), ripe())
    check("and crafts after", step(150, crafted) ~= nil)
    base("craft")
    step(60, crafted)
    step(15)
    check("it leaves alone what is turned off", ripe() == #crops and crafted() and not core.automaton:isGuard())
    base("grow")
    for i, crop in ipairs(crops) do crop.grown = 0 end
    core:forget(3)
    core:teach("Both", Spell:new("Area", {"Grow", "Harvest"}))
    step(6)
    local states = core.automaton.jobStates
    check("a spell that harvests too isnt used without harvesting", states ~= nil and states.grow.kind == "bad"
        and crops[1]:quickLeft() <= 0 and crops[5]:quickLeft() <= 0)

    -- Guarding in between
    local function foe()
        -- An enemy that stands on the way through the field and does nothing
        local enemy = ENTITY_REGISTRY.Zombie:new(core.x + 7.5 * TILE_SIZE, core.y - 40)
        Levels.setLevel(enemy, 1, enemy.build)
        enemy.hpBar.maxHP, enemy.hpBar.currentHP = 100000, 100000
        enemy.contactDamage = 0
        map.enemies:addEnemy(enemy)
        pinned, enemy.stayX, enemy.stayY = enemy, enemy.body:getPosition()
        return enemy
    end
    for i, first in ipairs({"guard", "craft"}) do
        pinned = nil
        base(first, first == "guard" and "craft" or "guard")
        step(2)
        local enemy = foe()
        local full = enemy.hpBar.currentHP
        enemy.hpBar.regen, enemy.hpBar.baseRegen = 0, 0
        local done = step(60, crafted)
        local hurt = enemy.hpBar.currentHP < full
        if first == "guard" then
            check("guarding first, it fights and leaves its orders", done == nil and hurt)
            core:raise("craft")
            check("told to craft first in the middle of it, it does", step(60, crafted) ~= nil)
        else
            check("crafting first, it works past an enemy", done ~= nil and not hurt, tostring(done) .. " " .. tostring(hurt))
            check("and fights once that is done", step(20, function() return enemy.hpBar.currentHP < full end) ~= nil)
            core.orders[1].keep = 200
            step(3)
            step(20, function() return core.automaton.busy and core.automaton.casting == nil end)
            local before = enemy.hpBar.currentHP
            core.automaton:damage(1, 0, nil, enemy)
            check("one that hurts it is fought back", step(AUTOMATON_FIGHT_BACK, function() return enemy.hpBar.currentHP < before end) ~= nil)
            check("then it goes back to work", step(15, function() return core.automaton.busy end) ~= nil)
        end
    end
    core:turn("guard", false)
    check("without guarding enemies leave it alone", not core.automaton:isGuard())

    -- A joined player's copy of the automaton says the same
    local copy = ENTITY_REGISTRY.Automaton:new(0, 0)
    copy:applyNetState(core.automaton:netState())
    check("a copy knows how the jobs go", copy.jobStates ~= nil and copy.jobStates.craft ~= nil and copy.jobStates.craft.text == core.automaton.jobStates.craft.text)
    copy:destroy()
    AUTOMATON_SPELLS = most
    currentWorld, game_state = world, state
    initVars()
end


function Tests.spellScreens()
    section = "spell screens"
    -- The grimoire lists every rune once, and the editor has numbers for any circle
    local Grimoire = require "ui.grimoire"
    local SpellEditor = require "ui.spellEditor"
    local Spell = require "magic.spell"
    local Players = require "entities.players"
    local listed, twice, runes = {}, 0, 0
    for i, group in ipairs(Grimoire.groups()) do
        for j, rune in ipairs(group.runes) do
            twice = twice + (listed[rune.name] and 1 or 0)
            listed[rune.name] = true
        end
    end
    for name in pairs(RUNE_REGISTRY) do
        runes = runes + (listed[name] and 0 or 1)
    end
    check("every rune is in the grimoire once", twice == 0 and runes == 0)
    check("a modifier says what it works on", type(Grimoire.worksOn(RUNE_REGISTRY.Speed)) == "string" and Grimoire.worksOn(RUNE_REGISTRY.Bullet) == nil)

    initVars()
    local book = Players.localPlayer.spellbook
    local editor = SpellEditor:new(book)
    local function values(spell, main)
        local found = {}
        for i, line in ipairs(editor:infoLines(spell, main)) do
            found[line[1] or line.heading] = line[2] or true
        end
        return found
    end
    for name, rune in pairs(RUNE_REGISTRY) do
        if rune.kind == "form" then
            local spell = Spell:new(name, {"Fire", false, "Poison", {"OnHit", Spell:new("Area", {"Frost"})}})
            local found = values(spell, true)
            check(name .. " has its numbers", found.Mana ~= nil and found.Complexity ~= nil and found.Runes and found.Color)
        end
    end
    local child = Spell:new("Area", {"Frost"})
    local found = values(Spell:new("Bullet", {{"OnHit", child}}), true)
    check("what a trigger costs shows", found["  onHit"] ~= nil)
    check("a triggered circle has no cooldown", values(child, false).Cooldown == "none")
end


function Tests.digRule()
    section = "dig rule"
    -- Only a circle with a Dig rune hurts blocks, conjured walls take any spell, and decorations are blocks like any other
    local Spell = require "magic.spell"
    local Players = require "entities.players"
    local Building = require "world_utils.building"
    local Inventories = require "items.inventories"
    local Popups = require "world_utils.popups"
    initVars()
    map:emptyMap()
    local player = Players.localPlayer
    local cx, cy = 50, 50
    for x = cx - 8, cx + 12 do for y = cy - 8, cy + 8 do map:set(x, y, nil) end end
    local tx, ty = map:mapToTile(cx, cy)
    local wallX, wallY = (tx + 0.5) * TILE_SIZE, (ty + 0.5) * TILE_SIZE
    player.body:setPosition(wallX - 5 * TILE_SIZE, wallY - 4 * TILE_SIZE)
    player.combatStats = require("components.stats.combatStats")(player)
    player.combatStats.digCap = 30
    local function shoot(name, form, runes)
        -- One cast at a fresh block of that name, how much of its health is gone(all of it when it broke)
        map:set(cx, cy, map:newBlock(name, cx, cy))
        manageHitbox()
        local block = map:get(cx, cy)
        local before = block.hpBar.currentHP
        player.combatStats.mana = 1000
        Spell:new(form, runes):shoot(player, wallX - 1.5 * TILE_SIZE, wallY, 1, 0, true)
        for i = 1, 60 do
            map:refreshHitbox(cx, cy)
            p_world:update(1 / 60)
            spells:update(1 / 60)
        end
        for i = #spells.spells, 1, -1 do
            spells:destroy(spells.spells[i].instance)
        end
        return map:get(cx, cy) == nil and before or before - map:get(cx, cy).hpBar.currentHP
    end
    for i, form in ipairs({"Bullet", "Laser", "Area"}) do
        local plain, dig = shoot("Dirt", form, {"Damage"}), shoot("Dirt", form, {"Dig"})
        check(form .. " only digs with Dig", plain == 0 and dig > 0, plain .. " " .. dig)
        plain, dig = shoot("TowerShelf", form, {"Damage"}), shoot("TowerShelf", form, {"Dig"})
        check(form .. " only breaks a shelf with Dig", plain == 0 and dig > 0, plain .. " " .. dig)
        check(form .. " hurts a conjured wall without it", shoot("ManaBlock", form, {"Damage"}) > 0)
    end

    -- Broken it drops itself, and is carried, placed and picked up like a station
    map:emptyMap()
    for x = cx - 3, cx + 3 do for y = cy - 3, cy + 3 do map:set(x, y, nil) end end
    map:set(cx, cy - 1, map:newBlock("StoneBricks", cx, cy - 1))
    map:set(cx, cy, map:newBlock("TowerShelf", cx, cy))
    local dropped = nil
    local spawn = map.drops.spawn
    map.drops.spawn = function(self, item) dropped = item end
    map:get(cx, cy):damage(100, 30)
    map.drops.spawn = spawn
    check("a broken shelf drops itself", dropped == "TowerShelf" and map:get(cx, cy) == nil, dropped)
    player.body:setPosition(wallX - 2 * TILE_SIZE, wallY)
    player.inventory.slots[player.hotbarSlot] = {item = "TowerShelf", count = 1}
    check("a shelf can be placed", Building.place(player, wallX, wallY) and map:get(cx, cy).name == "TowerShelf")
    player.inventory.slots[player.hotbarSlot] = {item = "Dirt", count = 1}
    check("nothing goes over it", not Building.place(player, wallX, wallY) and map:get(cx, cy).name == "TowerShelf")
    player:interactAt(cx, cy, true)
    check("and picked up by hand", map:get(cx, cy) == nil and Inventories.count(player.inventory, "TowerShelf") == 1)
    for name, class in pairs(BLOCK_REGISTRY) do
        if class.decor then
            check(name .. " is an item", ITEM_REGISTRY[name] ~= nil and ITEM_REGISTRY[name].block == name)
        end
    end

    -- The hint comes for someone who keeps trying, not for a stray shot
    local said, add = 0, Popups.add
    Popups.add = function(text) said = said + (text == "Needs a Dig rune" and 1 or 0) end
    local dirt = map:newBlock("Dirt", cx, cy)
    player.noDig, player.tooHardAt = nil, nil
    for i = 1, NEEDS_DIG_HITS - 1 do dirt:needsDig({player = player}) end
    check("quiet for a stray shot", said == 0)
    dirt:needsDig({player = player})
    dirt:needsDig({player = player})
    check("told once for keeping at it", said == 1, said)
    Popups.add = add
    initVars()
end


function Tests.closedWindowClicks()
    section = "closed window clicks"
    -- Closing a window while the mouse is over its text box gives the mouse back to the game
    local Slab = require "libraries.Slab"
    local Mouse = require "libraries.Slab.Internal.Input.Mouse"
    local position = Mouse.Position
    Mouse.Position = function() return 150, 150 end
    local function frame(open)
        Slab.Update(TICK)
        if open then
            Slab.BeginWindow("ClosedWindowTest", {X = 100, Y = 100, W = 200, H = 200, AutoSizeWindow = false, NoSavedSettings = true})
            Slab.SetCursorPos(110, 140, {Absolute = true})
            Slab.Input("ClosedWindowBox", {Text = "", W = 150, H = 30})
            Slab.EndWindow()
        end
        Slab.Draw()
    end
    for i = 1, 4 do
        frame(true)
    end
    check("the mouse is over the text box", require("libraries.Slab.Internal.UI.Region").GetHotInstanceId():find("ClosedWindowBox", 1, true) ~= nil)
    frame(false)
    frame(false)
    check("closing the window lets go of the mouse", Slab.IsVoidHovered())
    Mouse.Position = position
end


function Tests.liveBlocks()
    section = "live blocks"
    -- What blocks change on their own reaches joined computers(see network/liveSync)
    local LiveSync = require "network.liveSync"
    local ManaNetwork = require "world_utils.manaNetwork"
    local Players = require "entities.players"
    for name, class in pairs(BLOCK_REGISTRY) do
        for i, field in ipairs(class.netLive or {}) do
            local block = class:new(0, 0, TILE_SIZE, TILE_SIZE)
            check(name .. "'s " .. field .. " is a plain value", type(block[field]) ~= "table")
        end
    end
    initVars()
    local me = Players.localPlayer
    me.name = me.name or "Al"
    local px, py = me:mapCenter()
    local x, y = math.floor(px) + 2, math.floor(py)
    local battery = map:newBlock("ManaBattery", x, y)
    map:set(x, y, battery)
    battery:placeParts()
    local forge = map:newBlock("Forge", x + 3, y)
    map:set(x + 3, y, forge)
    LiveSync.collect(true)
    check("nothing to send while nothing changes", #LiveSync.collect() == 0)
    battery.mana = 512.34
    forge.progress, forge.state, forge.powered = 2.5, "Working (powered)", true
    local list = LiveSync.collect()
    check("only what changed is sent", #list == 2, #list)
    check("everything for who came later", #LiveSync.collect(true) >= 2)
    battery.mana, forge.progress, forge.state, forge.powered = 0, 0, "Idle", nil
    LiveSync.apply(list)
    check("a battery's mana arrives", battery.mana == 512.3, battery.mana)
    check("and a forge's work", forge.progress == 2.5 and forge.state == "Working (powered)" and forge.powered == true)
    LiveSync.apply({{x = x, y = y, state = {mana = "lots", feedPlayer = true}}, {x = x, y = y}, {}, {x = 1, y = 1, state = {mana = 5}}})
    check("nonsense is left out", battery.mana == 512.3 and not battery.feedPlayer)
    -- A joined computer links the network but leaves the mana alone
    local controller = map:newBlock("ManaController", x, y + 4)
    map:set(x, y + 4, controller)
    controller:placeParts()
    me.manaBar.currentMana = me.manaBar.maxMana
    ManaNetwork.follow(1)
    check("a joined player's network is known", ManaNetwork.inReach(me)[1] == battery and battery.mana == 512.3)
    ManaNetwork.update(1)
    check("the host's fills it, the controller first", controller.mana > 0 and battery.mana == 512.3)
end


function Tests.automatonUpkeep()
    section = "automaton upkeep"
    local Players = require "entities.players"
    -- An owner's first automaton is free, the others live on the owner's mana network(see AutomatonCore:keep)
    local AutomatonTest = require "tools.automatonTest"
    local Simulation = require "world_utils.simulation"
    local ManaNetwork = require "world_utils.manaNetwork"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 5)
    local first = AutomatonTest.start(true)[1]
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            manageHitbox()
            p_world:update(1 / 60)
            ManaNetwork.update(1 / 60)
            Simulation.update(1 / 60)
            map.automatons:update()
            if done ~= nil and done() then return i / 60 end
        end
    end
    check("the first automaton comes", step(5, function() return first.automaton ~= nil end) ~= nil)
    step(1.5)
    check("and is free", first:isFree() and not first.resting)
    local controller = first.controller
    local second = controller:putIn(2, "IronAutomatonCore")
    second:setSpot(first.mx + 17, first.my)
    step(3)
    check("the next one needs mana", second.resting and second.automaton == nil and not second:isFree() and first.automaton ~= nil)
    check("its controller says so", controller:isResting(2) and not controller:isResting(1), controller.restingSlots)

    local battery = map:newBlock("ManaBattery", second.mx + 2, second.my)
    battery.networkOwner = Players.localPlayer.name
    map:set(battery.mx, battery.my, battery)
    battery:placeParts()
    battery.mana = 1000
    step(3)
    check("a battery that isnt joined to the controller doesnt help", second.resting and battery.mana == 1000)
    for i = 1, 4 do
        local conduit = map:newBlock("ManaConduit", controller.mx + 1 + i * 4, controller.my + 3)
        conduit.networkOwner = Players.localPlayer.name
        map:set(conduit.mx, conduit.my, conduit)
    end
    Players.localPlayer.manaBar.currentMana = 0       -- Or its regen fills the network
    Players.localPlayer.manaBar.manaRegen = 0
    battery.feedPlayer = false
    controller.mana = 0
    battery.mana = AUTOMATON_UPKEEP * AUTOMATON_WAKE - 1
    step(3)
    check("a drop of mana isnt enough to come back", second.resting and battery.mana == AUTOMATON_UPKEEP * AUTOMATON_WAKE - 1)
    battery.mana = 1000
    check("with mana it comes back", step(4, function() return second.automaton ~= nil end) ~= nil and not second.resting)
    second.automaton.manaBar.currentMana = second.automaton.manaBar.maxMana
    battery.mana = 1000
    step(10)
    local paid = 1000 - battery.mana
    check("it pays its upkeep", paid > AUTOMATON_UPKEEP * 9 - 0.01 and paid < AUTOMATON_UPKEEP * 11 + 0.01, paid)
    Inventories.add(second.carried, "IronOre", 3)
    battery.mana = 0
    check("without mana it is called back", step(3, function() return second.automaton == nil end) ~= nil and second.resting)
    check("and keeps what it carried", second.carried.slots[1] and second.carried.slots[1].count == 3)

    -- Who is free is saved, and passes on when that core is gone
    local again = savedCore(second)
    check("it is saved who rests", again.resting and not again:isFree() and Inventories.count(again.carried, "IronOre") == 3)
    controller:takeOut(1)
    check("without it the next one is free", second:isFree() and step(4, function() return second.automaton ~= nil end) ~= nil)
    currentWorld, game_state = world, state
end


function Tests.blockScreens()
    -- Every block with a screen has one that fits next to the bag
    local seenPanels = {}
    for name, class in pairs(BLOCK_REGISTRY) do
        if type(class.panel) == "string" and not seenPanels[class.panel] then
            seenPanels[class.panel] = true
            local Panel = require(class.panel)
            check(class.panel .. " is wide", type(Panel.size) == "function" and type(Panel.update) == "function")
        end
    end
    -- What a spell shows is what its caster casts
    local SpellView = require "ui.spellView"
    local Spell = require "magic.spell"
    local caster = {combatStats = ENTITY_REGISTRY.Automaton.statsAt(5, require("components.equipment")())}
    local spell = Spell:new("Bullet", {"Damage"})
    local rows = SpellView.rows(spell, caster)
    local values = {}
    for i, row in ipairs(rows) do
        values[row[1]] = row[2]
    end
    check("a spell in its caster's numbers", values.Damage ~= nil and values.Mana == tostring(spell:getManaCost(caster)))
end


function Tests.blockCracks()
    local Map = require "world_utils.map"
    local Popups = require "world_utils.popups"
    local Players = require "entities.players"
    local real = map
    local said, redrawn, changed = 0, 0, 0
    map = setmetatable({center = {x = 0, y = 0}, get = function() return nil end, blockChanged = function() changed = changed + 1 end,
        redraw = function() redrawn = redrawn + 1 end, hurt = {}}, {__index = Map})
    local onAdd = Popups.onAdd
    Popups.onAdd = function(text) said = said + (text == "Too hard" and 1 or 0) end
    local block = BLOCK_REGISTRY.Stone:new(0, 0, TILE_SIZE, TILE_SIZE)
    block.hpBar.currentHP, block.hpBar.maxHP = 100, 100
    local stages = {}
    for i = 1, 9 do
        block:damage(10, 1000)
        table.insert(stages, block:cracks())
    end
    check("cracks at 75, 50 and 25 percent", table.concat(stages) == "001122233", table.concat(stages))
    check("drawn again only when they change", redrawn == 3 and changed == 9, redrawn .. " " .. changed)
    for i = 1, #BLOCK_CRACKS do
        check("cracks " .. i .. " have a picture", BLOCK_TILES["crack" .. i] ~= nil)
    end

    local who = {name = "a player"}
    local isPlayer = Players.isPlayer
    Players.isPlayer = function(each) return each == who end
    local hp = block.hpBar.currentHP
    block:damage(10, 0, {player = who})
    check("a spell that isnt for digging says nothing", said == 0)
    block:damage(10, 0, {player = who, digs = true})
    block:damage(10, 0, {player = who, digs = true})
    check("a digging one says too hard, once at a time", said == 1, said)
    check("and the block keeps its health", block.hpBar.currentHP == hp)
    who.tooHardAt = nil
    block:damage(10, 0, {player = {name = "a guard"}, digs = true})
    check("nobody else is told", said == 1, said)
    local Spell = require "magic.spell"
    -- Left alone it heals, a hit starts the wait over
    map.peek = function() return block end
    block.hpBar.currentHP = 100
    block:damage(90, 1000)
    map:healBlocks(BLOCK_HEAL_DELAY - 1)
    check("a block waits before healing", block.hpBar.currentHP == 10)
    block:damage(1, 1000)
    map:healBlocks(BLOCK_HEAL_DELAY - 1)
    check("a hit starts the wait over", block.hpBar.currentHP == 9)
    local told = changed
    for i = 1, 60 * (BLOCK_HEAL_TIME + 2) do
        map:healBlocks(1 / 60)
    end
    check("then it is whole again", block.hpBar.currentHP == 100 and next(map.hurt) == nil and not block:hasOwnState())
    check("told only when its cracks change", changed - told == 4, changed - told)
    block:damage(90, 1000)
    map.peek = function() return nil end
    map:healBlocks(1)
    check("a block that is gone is forgotten", next(map.hurt) == nil)
    local wall = {heals = BLOCK_REGISTRY.ManaBlock.heals}
    map:blockHurt(wall)
    check("mana blocks dont heal", next(map.hurt) == nil)

    check("Dig makes a spell a digging one", Spell:new("Bullet", {"Dig"}):getParams().digs == true
        and not Spell:new("Bullet", {"Damage"}):getParams().digs)
    Popups.onAdd = onAdd
    Players.isPlayer = isPlayer
    map = real
end


function Tests.bagScreen()
    section = "bag"
    -- The bag and the one window in the middle(see ui/characterScreen, UIHandler:toggleCharacterScreen)
    local Players = require "entities.players"
    local AutomatonTest = require "tools.automatonTest"
    local Inventories = require "items.inventories"
    local Spellbooks = require "magic.spellbooks"
    local world, state = currentWorld, game_state
    AutomatonTest.start(true)
    local player = Players.localPlayer
    local ui = setmetatable({}, {__index = require "ui.uiHandler"})
    local function middle() return ui.characterScreen and (ui.characterScreen.middle or "nothing") or "closed" end

    ui:toggleCharacterScreen()
    check("Tab opens only the bag", middle() == "nothing", middle())
    ui:toggleCharacterScreen("character")
    check("the character opens next to it", middle() == "character", middle())
    ui:toggleCharacterScreen("crafting")
    check("crafting takes its place", middle() == "crafting", middle())
    ui:toggleCharacterScreen("crafting")
    check("the key again closes only the window", middle() == "nothing", middle())
    ui:toggleCharacterScreen()
    ui:toggleCharacterScreen("crafting")
    ui:toggleCharacterScreen("crafting")
    check("the bag goes with the window it came with", middle() == "closed", middle())

    -- A crafting station opens crafting, a chest itself, and each closes the other
    local Player, real, asked = require "entities.player", uihandler, false
    local ask = Player.askHost
    uihandler = ui
    local station, chest
    local px, py = player.body:getPosition()
    for x = -40, 40 do
        for y = -30, 30 do
            local block = map:blockAt(px + x * TILE_SIZE, py + y * TILE_SIZE)
            if block ~= nil and block.name == "WoodworkingStation" then station = block end
            if block ~= nil and block.chest then chest = chest or block end
        end
    end
    player.body:setPosition(station.x, station.y)
    Player.askHost = function() asked = true return true end      -- Like a joined player
    player:interactAt(station.mx, station.my)
    Player.askHost = ask
    check("a station opens crafting on the player's own screen", middle() == "crafting" and not asked, middle())
    local crafting = ui.characterScreen.crafting
    player.inventory.slots = {}
    for i = 1, player.inventory.size do player.inventory.slots[i] = false end
    Inventories.add(player.inventory, "SlimeGel", 2)
    crafting:layout()
    check("it lists the station's recipes", #crafting.cells > 10, #crafting.cells)
    check("and picks one there is enough for", crafting.times[crafting.picked] > 0, crafting.picked.output)
    crafting.category = "Ink"
    crafting:layout()
    local ink = #crafting.cells > 0
    for i, cell in ipairs(crafting.cells) do ink = ink and cell.recipe.category == "Ink" end
    check("a category shows only its own", ink, #crafting.cells)
    crafting:make(crafting.picked)
    check("Make all uses what there is", Inventories.count(player.inventory, "SlimeInk") == 1 and Inventories.count(player.inventory, "SlimeGel") == 0)
    -- A joined player's recipe is found by what it is: two computers dont have them in the same order
    local Crafting = require "items.crafting"
    local seen, twice = {}, nil
    for i, recipe in ipairs(RECIPE_REGISTRY) do
        local key = Crafting.keyOf(recipe)
        twice = twice or (seen[key] and key)
        seen[key] = true
    end
    check("no two recipes share a key", twice == nil, twice)
    local recipe = crafting.picked
    local first = RECIPE_REGISTRY[1]
    RECIPE_REGISTRY[1], RECIPE_REGISTRY[#RECIPE_REGISTRY] = RECIPE_REGISTRY[#RECIPE_REGISTRY], first
    check("found in another order", Crafting.byKey(Crafting.keyOf(recipe)) == recipe and Crafting.byKey(Crafting.keyOf(first)) == first)
    RECIPE_REGISTRY[1], RECIPE_REGISTRY[#RECIPE_REGISTRY] = first, RECIPE_REGISTRY[1]
    check("and nothing for nonsense", Crafting.byKey(7) == nil and Crafting.byKey(nil) == nil)
    ui:openStation(chest)
    check("a chest takes the place of crafting", middle() == "nothing" and ui.characterScreen.block == chest)
    ui:toggleCharacterScreen("character")
    check("and closes for the character", middle() == "character" and ui.characterScreen.block == nil)
    ui.characterScreen:close()
    uihandler = real

    -- The core's screen: what its spell does in the automaton's hands, and clicks on its gear
    local ControllerPanel = require "ui.controllerPanel"
    local SlotWidget = require "ui.slotWidget"
    local Spell = require "magic.spell"
    local function rows(spell, gear)
        local values = {}
        for i, row in ipairs(ControllerPanel.spellRows(spell, 5, gear)) do
            values[row[1]] = {value = row[2], bad = row[3]}
        end
        return values
    end
    local bullet = Spell:new("Bullet", {"Damage", "Damage"})
    local plain = rows(bullet, {})
    check("a spell says what it does", plain.Damage ~= nil and plain.Mana ~= nil and plain.Speed ~= nil)
    check("within what the automaton takes", not plain.Complexity.bad, plain.Complexity.value)
    check("a farming spell says no damage", rows(Spell:new("Area", {"Harvest"}), {}).Damage == nil)
    local many = {}
    for i = 1, SPELL_SLOTS do many[i] = "Damage" end
    check("too complex is marked", rows(Spell:new("Bullet", many), {}).Complexity.bad == (Spell:new("Bullet", many):getParams().complexity
        > ENTITY_REGISTRY.Automaton.statsAt(5, {}).maxComplexity))
    local hand = {held = {item = "IronHelmet", count = 1}, owner = player}
    local slot = SlotWidget.click(false, hand, function() return true end)
    check("a click puts gear in", slot and slot.item == "IronHelmet" and hand.held == nil)
    slot = SlotWidget.click(slot, hand, function() return true end)
    check("and takes it out", slot == false and hand.held.item == "IronHelmet")
    local kept, why = SlotWidget.click(false, hand, function() return false, "no" end)
    check("not where it doesnt fit", kept == false and why == "no" and hand.held ~= nil)

    -- A spell on a letter the game uses now: the letter would do both
    local book = Spellbooks.toData(Spellbooks.default())
    book.quick = {[CRAFTING_KEY] = book.spells[1].id, f = book.spells[1].id}
    book = Spellbooks.fromData(book)
    check("a quick-cast key the game took is dropped", book.quick[CRAFTING_KEY] == nil and book.quick.f ~= nil)
    currentWorld, game_state = world, state
end


function Tests.automatonPatrol()
    section = "automaton patrol"
    -- The points an automaton walks between(see AutomatonCore:mark, Automaton:patrol)
    local AutomatonTest = require "tools.automatonTest"
    local Spell = require "magic.spell"
    local Simulation = require "world_utils.simulation"
    local ScreenSync = require "network.screenSync"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 5)
    local core = AutomatonTest.start(true)[1]
    local cx, cy = core:tilePos()
    local pinned = nil
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            if pinned ~= nil and not pinned.body:isDestroyed() then pinned.body:setPosition(pinned.stayX, pinned.stayY) end
            manageHitbox()
            p_world:update(1 / 60)
            Simulation.update(1 / 60)
            map.automatons:update()
            spells:update(1 / 60)
            if done ~= nil and done() then return i / 60 end
        end
    end
    local function at(index)
        local tx, ty = core.automaton:locate()
        local px, py = core:pointTile(core.points[index])
        return core.automaton.route == nil and tx == px and ty == py
    end
    step(3)

    -- Setting them
    check("a new core has no points", #core.points == 0)
    check("a click puts a point on the floor under it", core:mark(cx - 8, cy - 3) == true and #core.points == 1
        and core.points[1].dx == -8 and core.points[1].dy > -3, #core.points)
    check("a click on it takes it away", core:mark(cx - 8, cy - 3) == true and #core.points == 0)
    local ok, why
    core:setRadius(6)
    ok, why = core:mark(cx + 10, cy - 1)
    check("not outside its area", ok == false and why:find("outside") ~= nil and #core.points == 0, why)
    core:setRadius(AUTOMATON_RADIUS)
    step(3)

    -- Walking them in order
    core:mark(cx - 6, cy - 3)
    core:mark(cx + 12, cy - 1)
    core:mark(cx + 8, cy - 7)
    check("three points, one of them upstairs", #core.points == 3 and core.points[3].dy < -4, #core.points)
    local order, last = {}, nil
    step(120, function()
        for i = 1, 3 do
            if at(i) and last ~= i then
                last = i
                table.insert(order, i)
            end
        end
        return #order >= 7
    end)
    check("it walks them in order, again and again", table.concat(order) == "1231231", table.concat(order))
    check("with a way to all of them", #core.automaton:lostPoints() == 0)

    -- A post
    core.points = {core.points[2]}
    check("it goes to its post", step(30, function() return at(1) end) ~= nil)
    local left = false
    step(15, function() left = left or not at(1) end)
    check("and stays there", not left)
    core:teach("Damage", Spell:new("Bullet", {"Damage", "Damage"}))
    local enemy = ENTITY_REGISTRY.Zombie:new(core.x - 7 * TILE_SIZE, core.y - 40)
    enemy.contactDamage = 0
    map.enemies:addEnemy(enemy)
    pinned, enemy.stayX, enemy.stayY = enemy, enemy.body:getPosition()
    check("it leaves it to fight in its area", step(40, function() return enemy:isDead() end) ~= nil)
    pinned = nil
    check("and comes back to it", step(40, function() return at(1) end) ~= nil)

    -- One it cant get to is passed and told
    core:mark(cx - 6, cy - 3)
    table.insert(core.points, 2, {dx = 0, dy = -core.info.range})
    step(1)
    local lost = core.automaton:lostPoints()
    check("a point without a way is known", #lost == 1 and lost[1] == 2, table.concat(lost, " "))
    check("and passed", step(40, function() return at(3) end) ~= nil and step(40, function() return at(1) end) ~= nil)
    local copy = ENTITY_REGISTRY.Automaton:new(0, 0)
    copy:applyNetState(core.automaton:netState())
    check("a copy knows it too", #copy.pointsLost == 1 and copy.pointsLost[1] == 2)
    copy:destroy()
    core.points = {{dx = 0, dy = -core.info.range}}
    local arrivals = core.automaton.arrivals
    step(20)
    check("with no point it can get to it walks around", core.automaton.arrivals > arrivals)

    -- Saved, and sent by a joined player's screen
    core.points = {{dx = 3, dy = 0}, {dx = -4, dy = 1}}
    local again = savedCore(core)
    check("they are saved", #again.points == 2 and again.points[2].dx == -4)
    screenChanges(require("entities.players").localPlayer, core, function(data) data.points = {{dx = 5, dy = 0}, {dx = "x"}, 7, {dx = 900, dy = 0}} end)
    check("a screen's points are taken, broken ones arent", #core.points == 1 and core.points[1].dx == 5, #core.points)
    local old = core:saveData()
    old.points = nil
    again:load(old)
    check("one without has none", #again.points == 0)
    core.points = {}
    for i = 1, AUTOMATON_POINTS do core.points[i] = {dx = -20, dy = 0} end
    check("no more than it remembers", core:mark(cx + 12, cy - 1) == false and #core.points == AUTOMATON_POINTS)
    currentWorld, game_state = world, state
    initVars()
end


function Tests.overheads()
    section = "overheads"
    -- Levels over enemies(see Hud:drawOverhead) by the light they stand in, and the glow of slimes(see Slime:light)
    local Lighting = require "world_utils.lighting"
    local Hud = require "ui.hud"
    local world, state = currentWorld, game_state
    initVars()
    local slime = ENTITY_REGISTRY.Slime:new(0, 0)
    local hud = Hud:new(slime)
    local light, printed, scaled = 0, 0, false
    local realAt, realPrint = Lighting.at, love.graphics.print
    local function drawn(level)
        light, printed = level, 0
        hud:drawOverhead(0, 0)
        return printed
    end
    Lighting.at = function() return 0, light, 0 end
    love.graphics.print = function(text, x, y, r, sx)
        if text == "Lv " .. slime.level then
            printed = select(4, love.graphics.getColor())
            scaled = scaled or sx ~= nil or x % 1 ~= 0 or y % 1 ~= 0
        end
    end
    local ok, problem = pcall(function()
        check("no level over one in the dark", drawn(0.05) == 0)
        check("it comes with the light", drawn(0.2) > 0 and drawn(0.2) < 1)
        check("and is whole in a lit cave", drawn(0.35) == 1)
        check("on whole pixels at the font's size", not scaled)
    end)
    Lighting.at, love.graphics.print = realAt, realPrint
    check("it draws", ok, problem)
    for name in pairs({SmallSlime = 1, Slime = 1, BigSlime = 1}) do
        local each = ENTITY_REGISTRY[name]:new(64, 32)
        local x, y, color, strength
        each:light(function(...) x, y, color, strength = ... end)
        check(name .. " glows faintly in its color", color == each.color and strength == SLIME_GLOW and strength < 0.5 and x ~= nil and y ~= nil)
    end
    currentWorld, game_state = world, state
    initVars()
end


function Tests.brewingAutomaton()
    section = "brewing automaton"
    -- An automaton that brews potions(see jobs/brewing) in the drawn base, and a job of a mod(see registerAutomatonJob)
    local AutomatonTest = require "tools.automatonTest"
    local Spell = require "magic.spell"
    local Orders = require "items.orders"
    local Potions = require "items.potions"
    local Inventories = require "items.inventories"
    local Simulation = require "world_utils.simulation"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 7)
    local core, stock, goods, pot
    local function base()
        core = AutomatonTest.start(true)[1]
        local places = Orders.places(core)
        for i, chest in ipairs(places.chests) do
            if Inventories.isEmpty(chest.inventory) then goods = chest else stock = chest end
        end
        pot = places.stations.Cauldron[1]
        Inventories.add(stock.inventory, "RottenFlesh", 23)
        Inventories.add(stock.inventory, "Wheat", 30)
        for i, make in ipairs(Orders.all()) do
            if make.output == "HealingPotion" then
                local order = Orders.new(make)
                order.from, order.to = {x = stock.mx, y = stock.my}, {x = goods.mx, y = goods.my}
                core.orders = {order}
            end
        end
    end
    local function step(seconds, done)
        for i = 1, seconds * 60 do
            manageHitbox()
            p_world:update(1 / 60)
            map.time = map.time + 1 / 60
            Simulation.update(1 / 60)
            map.automatons:update()
            spells:update(1 / 60)
            if done ~= nil and i % 15 == 0 and done() then return i / 60 end
        end
    end
    local function said() local state = core.automaton and core.automaton.orderStates and core.automaton.orderStates[1] return state and state.text or "nothing" end
    local function total(name)
        local sum = Inventories.count(stock.inventory, name) + Inventories.count(goods.inventory, name) + Inventories.count(core.carried, name)
        for i, stack in ipairs({pot.inputs[1], pot.inputs[2], pot.inputs[3], pot.output}) do
            if stack and stack.item == name then sum = sum + stack.count end
        end
        return sum
    end

    -- Every form that can touch a cauldron, and what its runes make of it
    for i, each in ipairs({{"Bullet", {}, "HealingPotion", 2}, {"Area", {"Damage"}, "StrongHealingPotion", 2}, {"Laser", {"Decelerate"}, "LastingHealingPotion", 2},
        {"Bullet", {"Size"}, "HealingPotion", 3}}) do
        base()
        local name = each[1] .. " " .. table.concat(each[2], " ")
        if i == 1 then
            step(3)
            check("without a spell it says so", not core:can("brew") and said() == "It needs a spell to brew" and core.automaton.stuck, said())
        end
        core:teach("Brew", Spell:new(each[1], each[2]))
        if i == 1 then
            step(3)
            check("with one it waits to be told to", core:can("brew") and not core:does("brew") and said() == "Turn on Brew in its jobs"
                and Inventories.isEmpty(core.carried), said())
        end
        core:turn("brew", true)
        local time = step(200, function() return Inventories.count(goods.inventory, each[3]) >= each[4] * 4 and Inventories.isEmpty(core.carried) end)
        check(name .. ": it brews all it can and brings it to its chest", time ~= nil, said() .. " " .. total(each[3]))
        check(name .. ": out of exactly the ingredients", total("RottenFlesh") == 3 and total("Wheat") == 18 and total(each[3]) == each[4] * 4,
            total("RottenFlesh") .. " " .. total("Wheat") .. " " .. total(each[3]))
        step(4)
        check(name .. ": then it says what is missing", said() == "Needs 5 Rotten Flesh", said())
        print(string.format("  %s: 4 brews in %.0f s", name, time or 0))
    end

    -- More runes count with its level
    local make = Orders.find(core.orders[1].make)
    local strong = {{spell = Spell:new("Bullet", {"Damage", "Damage", "Damage"})}}
    check("as many runes count as its level allows", Orders.result(make, strong, 1).output == "StrongHealingPotion"
        and Orders.result(make, strong, 20).output == "StrongHealingPotion3" and make.output == "HealingPotion")
    check("no other potion counts as its own", Orders.isOutput(make, "StrongHealingPotion3") and not Orders.isOutput(make, "ManaPotion")
        and not Orders.isOutput(make, "Stone"))

    -- As many as it is told to keep
    base()
    core:teach("Brew", Spell:new("Bullet", {}))
    core:turn("brew", true)
    core.orders[1].keep = 3
    step(120, function() return Inventories.count(goods.inventory, "HealingPotion") >= 3 end)
    step(12)
    check("it keeps as many as it is told", total("HealingPotion") == 4 and said() == "Enough, it keeps 3", total("HealingPotion") .. " " .. said())
    local again = savedCore(core)
    check("its order is saved", #again.orders == 1 and Orders.same(again.orders[1], core.orders[1]) and again:does("brew"))

    -- A brew of somebody else is left alone, and it goes on with one it left
    core.orders[1].keep = false
    pot.inputs = {{item = "BatWing", count = 4}, {item = "Manaroot", count = 2}, false}
    core.automaton.job, core.automaton.lookForWork = nil, 0
    step(10)
    check("somebody else's brew is left alone", said():find("Waiting for the Cauldron") ~= nil and pot.inputs[1].count == 4 and pot.output == false, said())
    pot.inputs = {{item = "Wheat", count = 6}, {item = "RottenFlesh", count = 10}, false}
    step(60, function() return Inventories.count(goods.inventory, "HealingPotion") >= 8 end)
    check("it goes on with what is in it", Inventories.count(goods.inventory, "HealingPotion") >= 8, total("HealingPotion"))
    core.orders = {}
    step(60, function() return Inventories.isEmpty(core.carried) and core.automaton.job == nil end)
    pot.inputs, pot.output = {{item = "Wheat", count = 3}, {item = "RottenFlesh", count = 5}, false}, false
    local Tending = require "magic.tending"
    check("its spells brew only while it is at it", Tending.of({}, core.automaton, nil, core.spells[1].spell) == nil)
    core:turn("brew", false)
    check("it can be turned off", not core:does("brew") and core:can("brew"))

    -- A mod's job: found, done, shown and saved without anything else knowing it
    local cores = AutomatonTest.start(true)
    core = cores[1]
    local done, at = 0, nil
    registerAutomatonJob("polish", {title = "Polish", order = 45, seeks = {forges = function(block) return block.name == "Forge" end},
        find = function(automaton, places)
            if done > 0 then return nil, "All shiny", "good" end
            return {stage = "rub", block = places.forges[1]}, "Polishing", "good"
        end,
        stages = {rub = function(automaton, job, dt)
            local how = require("entities.automatonHands").goTo(automaton, job.block, dt)
            if how == "there" then done, at = done + 1, job.block.name end
            return how == "going"
        end}})
    core.jobs = getmetatable(core).newJobs(core.jobs)
    check("a mod's job is done", step(60, function() return done > 0 end) ~= nil and at == "Forge", done)
    step(3)
    check("and says how it goes", core.automaton.jobStates ~= nil and core.automaton.jobStates.polish ~= nil and core.automaton.jobStates.polish.text == "All shiny")
    core:turn("polish", false)
    local data = core:saveData()
    AUTOMATON_JOB_REGISTRY.polish, AUTOMATON_SEEKS.forges = nil, nil
    for i = #AUTOMATON_JOB_LIST, 1, -1 do
        if AUTOMATON_JOB_LIST[i].kind == "polish" then table.remove(AUTOMATON_JOB_LIST, i) end
    end
    core:load(data)
    check("a save goes on without the mod", #core.jobs == #AUTOMATON_JOB_LIST and not (function()
        for i, job in ipairs(core.jobs) do if job.kind == "polish" then return true end end end)())
    currentWorld, game_state = world, state
    initVars()
end


function Tests.farmAutomaton()
    section = "farm automaton"
    -- An automaton that was taught Grow and Harvest(see entities/automatonWork) in the drawn base
    local AutomatonTest = require "tools.automatonTest"
    local Automaton = require "entities.automaton"
    local Spell = require "magic.spell"
    local Orders = require "items.orders"
    local Inventories = require "items.inventories"
    local Simulation = require "world_utils.simulation"
    local Players = require "entities.players"
    local world, state = currentWorld, game_state
    love.math.setRandomSeed(tonumber(os.getenv("SEED")) or 7)
    for k, form in ipairs({"Area", "Bullet", "Laser"}) do
        local core = AutomatonTest.start(true)[1]
        local crops, tree = {}, nil
        for i, crop in ipairs(Orders.places(core).crops) do
            if crop.crop ~= nil and crop.crop.tree == nil then
                table.insert(crops, crop)
            elseif crop.isCrop then
                tree = crop
            end
        end
        check("the field and the sapling are in its area", #crops == 9 and tree ~= nil, #crops)
        tree.grown, tree.at = tree.crop.time, map.time       -- A tree in a moment
        for i, crop in ipairs(crops) do crop.grown, crop.at = i % 2 == 0 and crop.crop.time or 0, map.time end
        local goods = nil
        for i, chest in ipairs(Orders.places(core).chests) do
            if Inventories.isEmpty(chest.inventory) then goods = chest end
        end
        local function step(seconds, done)
            for i = 1, seconds * 60 do
                manageHitbox()
                p_world:update(1 / 60)
                map.time = map.time + 1 / 60
                Simulation.update(1 / 60)
                map.automatons:update()
                spells:update(1 / 60)
                if done ~= nil and i % 15 == 0 and done() then return i / 60 end
            end
        end
        local function food()
            local sum = 0
            for name, crop in pairs(CROP_REGISTRY) do sum = sum + Inventories.count(goods.inventory, crop.gives) end
            return sum
        end
        local spell = Spell:new(form, {"Harvest"})
        check(form .. " farm spells arent for fighting", not Automaton.fights(spell))
        core:teach("Harvest", spell)
        core.bringTo.harvest = {x = goods.mx, y = goods.my}
        local again = savedCore(core)
        check("where the harvest goes is saved", again.bringTo.harvest.x == goods.mx and again:can("harvest") and not again:can("grow"))
        step(1)
        check("it isnt a guard", not core.automaton:isGuard() and #core.automaton.spells == 0)
        local function ripe()
            local n = 0
            for i, crop in ipairs(crops) do n = n + (crop:isRipe() and 1 or 0) end
            return n
        end
        local time = step(240, function() return ripe() == 0 end)
        check(form .. ": it harvests the whole field", time ~= nil, ripe() .. " left, " .. tostring(core.automaton.jobStates and core.automaton.jobStates.harvest and core.automaton.jobStates.harvest.text))
        step(90, function() return food() > 0 and Inventories.isEmpty(core.carried) end)
        check(form .. ": and brings it to its chest", food() >= 5 and Inventories.isEmpty(core.carried), food())
        local wood = 0
        step(120, function() wood = Inventories.count(goods.inventory, "OakWood") return wood >= 3 end)
        check(form .. ": it cuts the tree and plants it again", wood >= 3 and map:peek(tree.mx, tree.my) ~= nil
            and map:peek(tree.mx, tree.my).name == "OakSapling", wood .. " " .. tostring(map:peek(tree.mx, tree.my) and map:peek(tree.mx, tree.my).name))
        print(string.format("  %s harvested its field in %.0f s", form, time or 0))
        core.spells = {}
        core:teach("Grow", Spell:new(form, {"Grow"}))
        local function slow()
            local n = 0
            for i, crop in ipairs(crops) do n = n + (crop:quickLeft() <= 0 and 1 or 0) end
            return n
        end
        local least = #crops
        step(90, function() least = math.min(least, slow()) return least <= 2 end)
        check(form .. ": it keeps the field growing", least <= 2, least .. " not quickened")
    end
    currentWorld, game_state = world, state
    initVars()
end


local ORDER = {"registry", "chests", "drops", "sets", "accessories", "offHand", "rods", "events", "echo", "poses", "origins", "toolLook", "graph", "shiftClick", "enemyArmor", "enemyTools", "golem", "storm", "bossLoot", "castle", "phoenix", "marsh", "toad", "perks", "towerGlyphs", "guides", "reactions", "speedups", "players", "anchors", "foes", "credit", "actors", "sides", "networks", "commands", "smoothing", "multiplayerMenu", "network", "spellGhosts", "spellLook", "ownState", "screens", "windups", "chat", "session", "enemyLevels", "dayAndNight", "explored", "rootedFlora", "structuresAway", "structureLooks", "looks", "footsteps", "sounds", "music", "portForward", "server", "saves", "wikiText", "backgroundBlocks", "unicorn", "bossPush", "bossFights", "pathfinder", "boundAutomaton", "guardAutomaton", "automatonOrders", "farming", "trees", "meals", "alchemy", "nightSight", "goals", "death", "sleep", "farmAutomaton", "brewingAutomaton", "overheads", "automatonJobs", "automatonPatrol", "bagScreen", "blockScreens", "blockCracks", "automatonUpkeep", "manaController", "remoteNode", "liveBlocks", "spellScreens", "closedWindowClicks", "digRule"}


function Tests.run()
    local only, listed = os.getenv("ONLY_TEST"), {run = true}
    for _, name in ipairs(ORDER) do listed[name] = true end
    for name in pairs(Tests) do
        if not listed[name] then
            table.insert(failed, name .. ": not in ORDER, it never runs")
        end
    end
    for _, name in ipairs(only and {only} or ORDER) do
        local ok, err = pcall(Tests[name])
        if not ok then
            table.insert(failed, name .. ": crashed: " .. tostring(err))
        end
    end
    for i, line in ipairs(failed) do
        print("FAIL " .. line)
    end
    print(string.format("Loot tests: %d passed, %d failed", passed, #failed))
    return #failed == 0
end

return Tests
