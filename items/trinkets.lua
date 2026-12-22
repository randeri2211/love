-- Trinkets and focuses, each carries an effect(see items/sets for the format): trinkets in their own slots
-- (ACCESSORY_SLOTS), two different ones at once, a focus in the off hand(with tomes and shields, see items/offHands),
-- so it takes the place of a second wand and a staff leaves no room for it. Trinkets tune one form or rune, a focus shapes a whole style:
-- an element, a form or casting itself. Where each comes from is decided one by one(structure chests for now)
-- recipes, for the ones that are made(see addRecipes in registry)
local TRINKETS = {
    {name = "GlassLens", displayName = "Glass Lens", tint = {0.7, 0.9, 1, 1},
        effect = {spells = {{form = "Laser", param = "width", mult = 1.4}}, text = {"Laser beams 40% wider"}}},
    {name = "SandHourglass", displayName = "Sand Hourglass", tint = {0.95, 0.8, 0.5, 1},
        effect = {spells = {{form = "Area", param = "expandTime", mult = 0.6}}, text = {"Area spells grow 40% faster"}}},
    {name = "Prism", displayName = "Prism", tint = {0.85, 0.7, 1, 1},
        effect = {spells = {{param = "count", add = 1, when = "count", above = 1}}, text = {"Split spells fan one more"}}},
    {name = "Feather", displayName = "Feather Charm", tint = {0.95, 0.95, 0.9, 1},
        effect = {spells = {{form = "Bullet", param = "speed", mult = 1.3}}, text = {"Bullets fly 30% faster"}}},
    -- Slime gel set into a wooden band: every Bullet, not only the main circle's like the Slime Core
    {name = "GelRing", displayName = "Gel Ring", tint = {0.5, 0.95, 0.5, 1},
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Trinkets",
            inputs = {{item = "SlimeGel", count = 8}, {group = "Wood", count = 2}}}},
        effect = {spells = {{form = "Bullet", param = "bounces", add = 1}}, text = {"Bullets bounce once more"}}},
    -- Bat wings set in copper: hears what moves in the dark(see Enemies:drawEcho)
    {name = "EchoCharm", displayName = "Echo Charm", tint = {0.62, 0.8, 0.95, 1},
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "BatWing", count = 4}, {item = "CopperBar", count = 2}}}},
        effect = {echoSight = true, text = {"Shows enemies near you", "that hide in the dark"}}},
    -- Cured zombie flesh set in copper: every kill feeds the wearer(see magic/gearEvents)
    {name = "GhoulCharm", displayName = "Ghoul Charm", tint = {0.66, 0.74, 0.5, 1},
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "CuredFlesh", count = 4}, {item = "CopperBar", count = 2}}}},
        effect = {on = {kill = {{heal = 5}}}, text = {"Heal 5 HP on every kill"}}},
    -- Elemental charms, the shards of the elemental zombies set in copper between the copper and iron tiers: their
    -- element resisted and stronger, a step below the Ember Focus
    {name = "CinderCharm", displayName = "Cinder Charm", tint = {1, 0.5, 0.22, 1},
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "Cinder", count = 4}, {item = "CopperBar", count = 2}}}},
        effect = {resist = {Fire = 15}, spells = {{param = "burnDps", mult = 1.15, when = "burnDps"}},
            text = {"+15 fire resistance", "Fire burns 15% hotter"}}},
    {name = "RimeCharm", displayName = "Rime Charm", tint = {0.6, 0.86, 1, 1},
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "RimeShard", count = 4}, {item = "CopperBar", count = 2}}}},
        effect = {resist = {Frost = 15}, spells = {{param = "frostTime", mult = 1.3, when = "frostSlow"}},
            text = {"+15 frost resistance", "Frost slows 30% longer"}}},
    {name = "BlightCharm", displayName = "Blight Charm", tint = {0.55, 0.85, 0.35, 1},
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "BlightShard", count = 4}, {item = "CopperBar", count = 2}}}},
        effect = {resist = {Poison = 15}, spells = {{param = "poisonMax", add = 1, when = "poisonDps"}},
            text = {"+15 poison resistance", "Poison stacks once more"}}},
    -- Cactus spines bound with bone: what hurts the wearer gets hurt back(see magic/gearEvents)
    {name = "ThornCharm", displayName = "Thorn Charm", tint = {0.45, 0.7, 0.38, 1},
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Trinkets",
            inputs = {{item = "Cactus", count = 6}, {item = "Bone", count = 2}}}},
        effect = {on = {hurt = {{thorns = 0.5}}}, text = {"Deals back 50% of the damage", "you take to whoever did it"}}},
    -- One more cast at once(see magic/playerCasting), a rare find in high level mage towers and the phoenix fortress
    {name = "TwinSigil", displayName = "Twin Sigil", tint = {1, 0.75, 0.4, 1},
        effect = {castSlots = 1, text = {"Cast one more spell at once"}}},
    -- Shows the ley lines(see world_utils/leyLines), for finding where a mana network can tap one
    {name = "LeyGoggles", displayName = "Ley Goggles", tint = {0.85, 0.6, 1, 1},
        recipes = {{station = "Forge", tier = 2, category = "Mana",
            inputs = {{item = "CopperBar", count = 4}, {item = "PlantFiber", count = 2}}}},
        effect = {leySight = true, text = {"Shows ley lines", "and the mana they give"}}},

    -- Trinkets with a perk(see items/sets): they change how the wearer moves, sees and lives, none makes spells stronger,
    -- so they are a choice against the ones above. icon is each one's own picture(assets/art32/icons)
    -- Start: from the marsh and the first camps
    {name = "FireflyLantern", displayName = "Firefly Lantern", icon = "fireflyLantern",
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Trinkets",
            inputs = {{item = "Firefly", count = 4}, {group = "Wood", count = 2}, {item = "PlantFiber", count = 2}}}},
        effect = {light = {0.9, 0.95, 0.6}, text = {"You give off light"}}},
    {name = "MagpieCharm", displayName = "Magpie Charm", icon = "magpieCharm",
        effect = {magnet = 2.5, text = {"Items fly to you from", "2.5 times as far"}}},
    {name = "MarshTreads", displayName = "Marsh Treads", icon = "marshTreads",
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Trinkets",
            inputs = {{item = "WillowWood", count = 4}, {item = "PlantFiber", count = 6}}}},
        effect = {sureFooted = true, text = {"Bog doesnt slow you"}}},
    -- Copper: getting around
    {name = "WingBrace", displayName = "Wing Brace", icon = "wingBrace",
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "BatWing", count = 8}, {item = "CopperBar", count = 3}}}},
        effect = {airJumps = 1, text = {"Jump once more in the air"}}},
    {name = "DriftSeed", displayName = "Drift Seed", icon = "driftSeed",
        effect = {glide = 4, text = {"Hold jump to fall slowly"}}},
    {name = "PlumbLine", displayName = "Plumb Line", icon = "plumbLine",
        recipes = {{station = "Forge", tier = 2, category = "Trinkets", inputs = {{item = "CopperBar", count = 4}, {item = "PlantFiber", count = 3}}}},
        effect = {reach = 4, text = {"Place blocks 4 tiles further"}}},
    {name = "ProspectorsLoupe", displayName = "Prospector's Loupe", icon = "prospectorsLoupe",
        effect = {oreSight = true, text = {"Ores near you glint", "through the rock"}}},
    -- Iron: from the mages, and an anchor to stand against what the bosses do
    {name = "ScholarsLens", displayName = "Scholar's Lens", icon = "scholarsLens",
        effect = {xpGain = 1.2, text = {"+20% XP"}}},
    {name = "StillwaterPendant", displayName = "Stillwater Pendant", icon = "stillwaterPendant",
        effect = {stillRegen = 2.5, text = {"Stand still for a second and", "mana comes back 2.5 times as fast"}}},
    {name = "AnchorStone", displayName = "Anchor Stone", icon = "anchorStone",
        recipes = {{station = "Forge", tier = 3, category = "Trinkets", inputs = {{item = "IronBar", count = 5}, {item = "Stone", count = 10}}}},
        effect = {pushTaken = 0.3, text = {"Pushes move you 70% less,", "your own recoil too"}}},
    -- Gold: two ways to live through a long fight
    {name = "BloodQuill", displayName = "Blood Quill", icon = "bloodQuill",
        recipes = {{station = "Forge", tier = 4, category = "Trinkets",
            inputs = {{item = "GoldBar", count = 3}, {item = "CuredFlesh", count = 6}, {item = "BoneInk", count = 2}}}},
        effect = {bloodCast = 0.6, text = {"Out of mana, spells cost health:", "0.6 HP a point, never your last 20%"}}},
    {name = "ClearBell", displayName = "Clear Bell", icon = "clearBell",
        recipes = {{station = "Forge", tier = 4, category = "Trinkets", inputs = {{item = "GoldBar", count = 5}, {item = "ArcaneDust", count = 4}}}},
        effect = {statusTime = 0.5, text = {"Burns, poison and frost", "leave you twice as fast"}}},
    -- Arcanite: after the golem, for the bosses it opens
    {name = "UndyingCoal", displayName = "Undying Coal", icon = "undyingCoal",
        recipes = {{station = "Forge", tier = 5, category = "Trinkets", inputs = {{item = "ArcaniteBar", count = 3}, {item = "Cinder", count = 8}}}},
        effect = {lastStand = {heal = 0.3, cooldown = 180}, text = {"A hit that would kill you leaves", "you at 30% health instead", "(once every 3 minutes)"}}},
    {name = "Metronome", icon = "metronome",
        recipes = {{station = "Forge", tier = 5, category = "Trinkets", inputs = {{item = "ArcaniteBar", count = 3}, {item = "ArcaneDust", count = 8}}}},
        effect = {freeCast = 5, text = {"Every 5th spell costs no mana"}}},
}

local FOCUSES = {
    -- An element: much stronger burns that spread once more when the burning one dies
    {name = "EmberFocus", displayName = "Ember Focus", tint = {1, 0.5, 0.25, 1},
        effect = {spells = {{param = "burnDps", mult = 1.3, when = "burnDps"}, {param = "burnSpread", add = 1, when = "burnDps"}},
            text = {"Fire burns 30% hotter", "Burns spread once more on a kill"}}},
    -- A form: lasers hit harder and wider
    {name = "LancerFocus", displayName = "Lancer Focus", tint = {0.6, 1, 0.8, 1},
        effect = {spells = {{form = "Laser", param = "damage", mult = 1.25}, {form = "Laser", param = "width", mult = 1.2}},
            text = {"Lasers deal 25% more damage", "Laser beams 20% wider"}}},
    -- Casting: faster circles, cheaper spells
    {name = "ArcaneFocus", displayName = "Arcane Focus", tint = {0.55, 0.6, 1, 1},
        effect = {castSpeed = 0.2, manaCost = 0.9, text = {"+20% cast speed", "Spells cost 10% less mana"}}},
    -- Casting the other way: mana comes from hitting, not waiting(arcane dust set in iron at the forge), the
    -- cooldown keeps a fan of split bullets from refilling it at once(see magic/gearEvents)
    {name = "SiphonFocus", displayName = "Siphon Focus", tint = {0.75, 0.45, 0.95, 1},
        recipes = {{station = "Forge", tier = 3, category = "Trinkets",
            inputs = {{item = "ArcaneDust", count = 6}, {item = "IronBar", count = 2}}}},
        effect = {manaRegen = -4, on = {hit = {{mana = 2, cooldown = 0.2}}},
            text = {"+2 mana when a spell hits", "(at most 5 times a second)", "-4 mana regen"}}},
}

for i, info in ipairs(TRINKETS) do
    registerItem(info.name, {displayName = info.displayName, maxStack = 1, icon = info.icon or "trinket", tint = info.tint,
        trinket = true, effect = info.effect, recipes = info.recipes})
end
for i, info in ipairs(FOCUSES) do
    registerItem(info.name, {displayName = info.displayName, maxStack = 1, icon = "focus", tint = info.tint,
        focus = true, offHand = "Focus", effect = info.effect, recipes = info.recipes})
end
