-- Loot and gear tests: started with --test the game loads its registries, runs these and quits(exit code 1 when any
-- fails). No world is loaded: where code reads the map or the player, a stand-in is put there for the test and taken
-- away after. Covers structure loot bands, drops, sets, trinkets and focuses, rod traits, gear events, echo marks,
-- icons and that every item a recipe, process or loot table names exists
local Structures = require "world_utils.structures"
local Equipments = require "items.equipments"
local Tools = require "items.tools"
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


local function with(globals, f)
    -- Runs f with some globals swapped for stand-ins, puts them back even when f fails
    local saved = {}
    for k, v in pairs(globals) do
        saved[k] = _G[k]
        _G[k] = v
    end
    local ok, err = pcall(f)
    for k in pairs(globals) do
        _G[k] = saved[k]
    end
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
        local share = (near1.CopperCap or 0) / N
        check("camp level 1 Copper Cap about 20%", share > 0.15 and share < 0.25, share)

        local far = fillMany(camp, 6, N)
        local core = (far.CopperCore or 0) / N
        check("camp level 6 Copper Core about 16%", core > 0.12 and core < 0.20, core)
        check("camp level 6 always copper bars", far.CopperBar == N)

        local parts = {IronCore = true, IronCap = true, IronTip = true, GoldCap = true}
        local accessories = {GlassLens = true, Prism = true, EmberFocus = true, LancerFocus = true, ArcaneFocus = true}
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
    check("the unicorn drops a horn rod", #(ENTITY_REGISTRY.Unicorn.lootChoice or {}) == 2)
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
        return Equipments.casting(equipment({focus = item}))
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
    check("focus slot effects count for flags", Equipments.has(equipment({focus = {item = "EchoCharm", count = 1}}), "echoSight"))
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.rods()
    section = "rods"
    local function hands(main, off)
        return Tools.effect(equipment({mainHand = main, offHand = off or false}))
    end
    local function wand(rod) return Tools.build("Wand", {rod, "WoodenCore", "WoodenCap"}) end
    local function staff(rod) return Tools.build("Staff", {rod, "WoodenCore", "WoodenCore", "WoodenTip"}) end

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
    local siphon = setmetatable({combatStats = {gearEvents = Equipments.casting(equipment({focus = "SiphonFocus"})).events},
        hpBar = {currentHP = 50, maxHP = 100}, manaBar = {currentMana = 10, maxMana = 100}}, {__index = Player})
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("Siphon Focus gives 2 mana on a hit", siphon.manaBar.currentMana == 12, siphon.manaBar.currentMana)
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("Siphon Focus waits for its cooldown", siphon.manaBar.currentMana == 12)
    siphon.manaBar.currentMana = 99
    siphon.gearCooldowns = nil
    GearEvents.fire(siphon, "hit", {damage = 5})
    check("mana caps at max", siphon.manaBar.currentMana == 100)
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
    with({player = {equipment = equip, body = body(0), isDead = function() return false end}}, function()
        local list = Enemies:new()
        list.enemies = {{body = body(5 * TILE_SIZE)}, {body = body(8 * TILE_SIZE)}, {body = body(40 * TILE_SIZE)},
            {body = body(3 * TILE_SIZE), dying = true}}
        light[8 * TILE_SIZE] = 1
        list:drawEcho()
        check("no marks without the charm", marks == 0)
        equip.trinket1 = {item = "EchoCharm", count = 1}
        list:drawEcho()
        check("only near enemies in the dark are marked", marks == 1, marks)
    end)
    Lighting.at, love.graphics.circle = realAt, realCircle
end


-- ----------------------------------------------------------------------------------------------------------------
function Tests.graph()
    section = "item graph"
    local ok, data = pcall(require("tools.lootGraph.dump").data)
    check("the export runs", ok, data)
    if ok then
        for _, name in ipairs({"BoneChestplate", "GelRing", "CinderCharm", "RimeCharm", "BlightCharm", "GhoulCharm",
                "ThornCharm", "EchoCharm", "SiphonFocus", "ArcaneInk", "CactusRod"}) do
            local item = data.items[name]
            check(name .. " is in the graph with an icon and tooltip", item ~= nil and item.icon ~= nil and item.tooltip ~= nil)
        end
        -- Plain materials have no tooltip in the game, only an icon
        for _, name in ipairs({"BatWing", "ArcaneDust", "BlightShard", "CuredFlesh"}) do
            check(name .. " is in the graph with an icon", data.items[name] ~= nil and data.items[name].icon ~= nil)
        end
    end
end


function Tests.run()
    for _, name in ipairs({"registry", "chests", "drops", "sets", "accessories", "rods", "events", "echo", "graph"}) do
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
