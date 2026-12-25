-- Balance report: started with --balance the game loads its registries, prints numbers to judge balance by and quits
-- Nothing here passes or fails, it is for reading. Everything goes through the game's own code(CombatStats, Spell,
-- Levels, Equipments), so the numbers are the ones the game uses. Stand-in creatures have no world: spells dont fly,
-- every shot is counted as a hit
local combatStats = require "components.stats.combatStats"
local Levels = require "components.stats.levels"
local Equipments = require "items.equipments"
local Tools = require "items.tools"
local Spell = require "magic.spell"
local MagicCircle = require "magic.magicCircle"

local Report = {}

local SIPHON_LIMIT = 5      -- Siphon Focus hits a second its cooldown allows(0.2s)


local function line(...)
    print(string.format(...))
end


local function title(text)
    print("")
    print("== " .. text .. " " .. string.rep("=", math.max(0, 74 - #text)))
end


local function zeroStats()
    local stats = {}
    for i, stat in ipairs(Levels.STATS) do
        stats[stat] = 0
    end
    return stats
end


local function equipment(items)
    -- Slot name -> item name or a built tool stack, the rest empty
    local equip = {}
    for i, slot in ipairs(ARMOR_SLOTS) do equip[slot.name] = false end
    for i, slot in ipairs(ACCESSORY_SLOTS) do equip[slot.name] = false end
    equip.mainHand, equip.offHand = false, false
    for slot, item in pairs(items) do
        equip[slot] = type(item) == "table" and item or {item = item, count = 1}
    end
    return equip
end


local function creature(hp, stats, equip, resistances, level)
    -- A stand-in with what CombatStats reads, its combat stats worked out. level for an enemy(see Enemy.scales)
    local c = {
        scales = level ~= nil, level = level,
        stats = stats or zeroStats(), equipment = equip, resistances = resistances,
        hpBar = {currentHP = hp, maxHP = hp, baseMaxHP = hp, baseRegen = 0, regen = 0},
        manaBar = {currentMana = BASE_MANA, maxMana = BASE_MANA, baseMaxMana = BASE_MANA, baseManaRegen = BASE_MANA_REGEN, manaRegen = BASE_MANA_REGEN},
        movement = {maxSpeed = BASE_MOVE_SPEED, baseMaxSpeed = BASE_MOVE_SPEED, jumpHeight = 1, baseJumpHeight = 1},
        selfBuff = function() return 1 end,
    }
    c.combatStats = combatStats(c)
    return c
end


local function enemy(name, level, hp, touch)
    -- An enemy of a class at a level: its HP and touch after its level's stat points(Levels.setLevel)
    local class = ENTITY_REGISTRY[name]
    local stats = zeroStats()
    local e = {stats = stats}
    Levels.setLevel(e, level, class.build or {})
    local c = creature(hp, stats, nil, rawget(class, "resistances"), level)
    local xp = class.xpReward or (name == "Slime" and SLIME_SIZES.big.xp) or 0
    return {hp = c.hpBar.maxHP, touch = touch * c.combatStats.touchScale, xp = xp * level}
end


-- ----------------------------------------------------------------------------------------------------------------
local function wand(rod, core, mote) return Tools.build("Wand", {rod, core or "WoodenCore", mote or "WoodenMote"}) end
local function staff(rod, core, mote) return Tools.build("Staff", {rod, core or "WoodenCore", core or "WoodenCore", mote or "WoodenMote"}) end

local BONE = {head = "BoneHelmet", chest = "BoneChestplate", legs = "BoneLeggings", feet = "BoneBoots"}

local function with(base, extra)
    local t = {}
    for k, v in pairs(base) do t[k] = v end
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local SETUPS = {
    {"Bare hands", {}},
    {"Oak Wand", {mainHand = wand("OakRod")}},
    {"Pine Wand", {mainHand = wand("PineRod")}},
    {"Cactus Wand", {mainHand = wand("CactusRod")}},
    {"Oak Staff", {mainHand = staff("LargeOakRod")}},
    {"Two Oak Wands", {mainHand = wand("OakRod"), offHand = wand("OakRod")}},
    {"Oak Wand, copper core and mote", {mainHand = wand("OakRod", "CopperCore", "CopperMote")}},
    {"Pine Wand + Bone set", with(BONE, {mainHand = wand("PineRod")})},
    {"Pine Wand + Bone set + Gel Ring", with(BONE, {mainHand = wand("PineRod"), trinket1 = "GelRing"})},
    {"Oak Wand + Arcane Focus", {mainHand = wand("OakRod"), offHand = "ArcaneFocus"}},
    {"Oak Wand + Siphon Focus", {mainHand = wand("OakRod"), offHand = "SiphonFocus"}},
    {"Oak Wand + Wooden Shield", {mainHand = wand("OakRod"), offHand = "WoodenShield"}},
    {"Oak Wand + Tome of Warding", {mainHand = wand("OakRod"), offHand = "WardingTome"}},
}


local function slots(runes)
    local s = {}
    for i = 1, SPELL_SLOTS do s[i] = runes[i] or false end
    return s
end


local function castNumbers(spell, caster)
    -- One cast of this spell by this caster: params after its gear(Spell.applyMods), damage with crits on average,
    -- seconds from one cast to the next(cooldown, then the circle builds again), mana
    local params = {}
    for k, v in pairs(spell:getParams()) do params[k] = v end
    Spell.applyMods(params, spell.core, caster)
    local cs = caster.combatStats
    local crit = 1 + cs.critChance * (cs.critMultiplier - 1)
    local hit = params.damage * cs.spellDamage * crit
    local windup = MagicCircle.timeline(spell, PLAYER_CAST_RING_TIME / cs.castSpeed, PLAYER_CAST_RUNE_TIME / cs.castSpeed).total
    local cycle = spell:getCooldown(caster) + windup
    return {params = params, hit = hit, cycle = cycle, mana = spell:getManaCost(caster), burn = (params.burnDps or 0) * (params.burnTime or 0)}
end


function Report.setups()
    title("Wand setups: a plain Bullet, a level 1 player with no stat points")
    line("%-34s %6s %6s %6s %6s %6s %7s %5s %5s", "Setup", "Hit", "Cycle", "DPS", "Mana", "Regen", "Kept", "Pier", "Bnce")
    local spell = Spell:new("Bullet", slots({}))
    for i, setup in ipairs(SETUPS) do
        local c = creature(BASE_HP, nil, equipment(setup[2]))
        local n = castNumbers(spell, c)
        local rate = 1 / n.cycle                  -- Casts a second at full speed
        local regen = c.manaBar.manaRegen
        local siphon = 0
        for j, entry in ipairs(c.combatStats.gearEvents.hit or {}) do
            siphon = siphon + (entry.mana or 0) * math.min(rate, entry.cooldown and 1 / entry.cooldown or rate)
        end
        -- Casts a second it can keep up forever: as fast as it can, or as fast as mana comes back
        local kept = n.mana > 0 and math.min(rate, (regen + siphon) / n.mana) or rate
        line("%-34s %6.1f %5.2fs %6.1f %6.1f %6.1f %7.1f %5d %5d", setup[1], n.hit, n.cycle, n.hit * rate, n.mana,
            regen + siphon, n.hit * kept, n.params.pierce or 0, n.params.bounces or 0)
    end
    line("Hit: damage of one hit with crits on average. Cycle: cooldown plus building the circle again.")
    line("DPS: at full speed. Regen: mana a second(Siphon counted as if every shot hits). Kept: DPS that")
    line("mana can keep up forever. Pierce and bounces are extra enemies a shot can reach, not counted in DPS.")
end


-- ----------------------------------------------------------------------------------------------------------------
local ENEMIES = {
    {"Zombie", ZOMBIE_HP, ZOMBIE_CONTACT_DAMAGE},
    {"ScorchedZombie", ENTITY_REGISTRY.ScorchedZombie.hp, ZOMBIE_CONTACT_DAMAGE},
    {"SkeletonArcher", SKELETON_HP, ARROW_DAMAGE, "arrow"},
    {"Bat", BAT_HP, BAT_TOUCH},
    {"Beetle", BEETLE_HP, BEETLE_TOUCH},
    {"Slime", SLIME_SIZES.big.hp, SLIME_SIZES.big.touch, "big"},
    {"ApprenticeMage", MAGE_HP, MAGE_TOUCH},
}
local LEVELS = {1, 3, 5, 8}


function Report.enemies()
    title("Enemies by level: HP, hit, shots to kill with an Oak Wand, hits to kill the player")
    local oak = creature(BASE_HP, nil, equipment({mainHand = wand("OakRod")}))
    local oakHit = castNumbers(Spell:new("Bullet", slots({})), oak).hit
    local plain = creature(BASE_HP, nil, equipment({}))
    local boned = creature(BASE_HP, nil, equipment(BONE))
    line("Oak Wand Bullet hit: %.1f. Bone set blocks %d%% of a hit.", oakHit, math.floor(boned.combatStats.damageReduction * 100 + 0.5))
    line("%-22s %-4s %6s %6s %6s %6s %8s %5s", "Enemy", "Lvl", "HP", "Hit", "Shots", "XP", "To kill", "Bone")
    for i, e in ipairs(ENEMIES) do
        for j, level in ipairs(LEVELS) do
            local n = enemy(e[1], level, e[2], e[3])
            local taken = n.touch * (1 - plain.combatStats.damageReduction)
            local takenBone = n.touch * (1 - boned.combatStats.damageReduction)
            line("%-22s %-4d %6.0f %6.1f %6d %6d %8d %5d", j == 1 and (e[1] .. (e[4] and (" (" .. e[4] .. ")") or "")) or "",
                level, n.hp, n.touch, math.ceil(n.hp / oakHit), n.xp, math.ceil(BASE_HP / taken), math.ceil(BASE_HP / takenBone))
        end
    end
    line("Hit: its touch(or arrow) after its level's Strength. To kill / Bone: its hits that kill 100 HP, bare or")
    line("in the full Bone set. Elemental touches also leave a status, not counted here.")
end


-- ----------------------------------------------------------------------------------------------------------------
function Report.storm()
    title("The Storm Elemental: seconds to beat it, a level 14 player")
    line("%-34s %6s %7s %9s %9s", "Setup", "Hit", "DPS", "Full mana", "Mana only")
    for i, setup in ipairs({
        {"Gold wand, Damage x2", {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Magmatic wand, Damage x2, Fire", {mainHand = wand("OakRod", "MagmaticCore")}, {"Damage", "Damage", "Fire"}},
        {"Magmatic staff, Damage x3", {mainHand = staff("LargeOakRod", "MagmaticCore")}, {"Damage", "Damage", "Damage"}},
        {"Oath wand, Damage x6", {mainHand = wand("LancewoodRod", "OathCore", "BannerMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
        {"Ember wand, Dmg x4, Speed, Fire", {mainHand = wand("ObsidianRod", "MagmaticCore", "EmberMote")}, {"Damage", "Damage", "Damage", "Damage", "Speed", "Fire"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 14, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local rate = 1 / n.cycle
        local kept = math.min(rate, c.manaBar.manaRegen / n.mana)
        line("%-34s %6.1f %7.1f %8.0fs %8.0fs", setup[1], n.hit, n.hit * rate, STORM_HP / (n.hit * rate), STORM_HP / (n.hit * kept))
    end
    line("Every shot hitting, but it flies: count on half. A burn isnt in the numbers.")
    line("Hits to kill 100 hp: strike %d, dash %d, trail %d", math.ceil(100 / STORM_STRIKE_DAMAGE),
        math.ceil(100 / STORM_DASH_DAMAGE), math.ceil(100 / STORM_TRAIL_DAMAGE))
end


function Report.phoenix()
    title("The Ice Phoenix: seconds to beat it, a level 14 player")
    line("%-34s %6s %7s %9s %9s %9s", "Setup", "Hit", "DPS", "Full mana", "Mana only", "Its egg")
    for i, setup in ipairs({
        {"Gold wand, Damage x2", {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Magmatic wand, Damage x2, Fire", {mainHand = wand("OakRod", "MagmaticCore")}, {"Damage", "Damage", "Fire"}},
        {"Magmatic staff, Damage x3", {mainHand = staff("LargeOakRod", "MagmaticCore")}, {"Damage", "Damage", "Damage"}},
        {"Oath wand, Damage x6", {mainHand = wand("LancewoodRod", "OathCore", "BannerMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
        {"Ember wand, Dmg x4, Speed, Fire", {mainHand = wand("ObsidianRod", "MagmaticCore", "EmberMote")}, {"Damage", "Damage", "Damage", "Damage", "Speed", "Fire"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 14, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local rate = 1 / n.cycle
        local kept = math.min(rate, c.manaBar.manaRegen / n.mana)
        line("%-34s %6.1f %7.1f %8.0fs %8.0fs %8.1fs", setup[1], n.hit, n.hit * rate, PHOENIX_HP / (n.hit * rate),
            PHOENIX_HP / (n.hit * kept), PHOENIX_EGG_HP / (n.hit * rate))
    end
    line("The egg hatches after %d seconds, then it is back at %d hp, then at %d.", PHOENIX_EGG_TIME,
        PHOENIX_HP * PHOENIX_REBIRTH, PHOENIX_HP * PHOENIX_REBIRTH ^ 2)
    line("Its weakness to Fire and a burn arent in the numbers. Hits to kill 100 hp: dive %d, ring %d, shard %d", math.ceil(100 / PHOENIX_DIVE_DAMAGE),
        math.ceil(100 / PHOENIX_RING_DAMAGE), math.ceil(100 / PHOENIX_SHARD_DAMAGE))
end


function Report.toad()
    title("The Marsh Toad: seconds to beat it, a level 14 player")
    line("%-34s %6s %7s %9s %9s", "Setup", "Hit", "DPS", "Full mana", "Mana only")
    for i, setup in ipairs({
        {"Gold wand, Damage x2", {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Magmatic wand, Damage x2", {mainHand = wand("OakRod", "MagmaticCore")}, {"Damage", "Damage"}},
        {"Magmatic staff, Damage x3", {mainHand = staff("LargeOakRod", "MagmaticCore")}, {"Damage", "Damage", "Damage"}},
        {"Oath wand, Damage x6", {mainHand = wand("LancewoodRod", "OathCore", "BannerMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
        {"Ember wand, Dmg x4, Speed, Fire", {mainHand = wand("ObsidianRod", "MagmaticCore", "EmberMote")}, {"Damage", "Damage", "Damage", "Damage", "Speed", "Fire"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 14, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local rate = 1 / n.cycle
        local kept = math.min(rate, c.manaBar.manaRegen / n.mana)
        line("%-34s %6.1f %7.1f %8.0fs %8.0fs", setup[1], n.hit, n.hit * rate, TOAD_HP / (n.hit * rate), TOAD_HP / (n.hit * kept))
    end
    line("Stuck tongues(x%.1f) and its weakness to Lightning arent in the numbers.", TOAD_STUCK_HURT)
    line("Hits to kill 100 hp: leap %d, shock %d, tongue and bite %d, gulp %d, burst %d, bubble %d",
        math.ceil(100 / TOAD_LEAP_DAMAGE), math.ceil(100 / TOAD_SHOCK_DAMAGE), math.ceil(100 / (TOAD_TONGUE_DAMAGE + TOAD_BITE_DAMAGE)),
        math.ceil(100 / TOAD_GULP_DAMAGE), math.ceil(100 / TOAD_BURST_DAMAGE), math.ceil(100 / TOAD_BUBBLE_DAMAGE))
end


function Report.bossParts()
    title("The bosses' parts: a level 14 player, Bullet with Damage x2")
    line("%-30s %6s %7s %7s %8s %9s", "Tool", "Hit", "DPS", "Mana", "Cooldown", "Mana only")
    local spell = {"Damage", "Damage"}
    for i, setup in ipairs({
        {"Gold wand", wand("OakRod", "GoldCore", "GoldMote")},
        {"Unicorn wand", wand("UnicornHornRod", "RadiantCore", "RadiantMote")},
        {"Golem wand", wand("ObsidianRod", "MagmaticCore", "EmberMote")},
        {"Storm wand", wand("FulguriteRod", "StormCore", "StormMote")},
        {"Phoenix wand", wand("PhoenixFeatherRod", "FrozenCore", "RimeMote")},
        {"Toad wand", wand("ToadboneRod", "VenomCore", "VenomMote")},
        {"Mixed: Obsidian, Storm mote", wand("ObsidianRod", "MagmaticCore", "StormMote")},
        {"Mixed: Obsidian, Rime mote", wand("ObsidianRod", "MagmaticCore", "RimeMote")},
        {"Gold staff", staff("LargeOakRod", "GoldCore", "GoldMote")},
        {"Unicorn staff", staff("LargeUnicornHornRod", "RadiantCore", "RadiantMote")},
        {"Golem staff", staff("LargeObsidianRod", "MagmaticCore", "EmberMote")},
        {"Storm staff", staff("LargeFulguriteRod", "StormCore", "StormMote")},
        {"Phoenix staff", staff("LargePhoenixFeatherRod", "FrozenCore", "RimeMote")},
        {"Toad staff", staff("LargeToadboneRod", "VenomCore", "VenomMote")},
        {"Mixed: Obsidian, Storm mote", staff("LargeObsidianRod", "MagmaticCore", "StormMote")},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 14, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment({mainHand = setup[2]}))
        local n = castNumbers(Spell:new("Bullet", slots(spell)), c)
        local kept = math.min(1 / n.cycle, c.manaBar.manaRegen / n.mana)
        line("%-30s %6.1f %7.1f %7.1f %7.2fs %9.1f", setup[1], n.hit, n.hit / n.cycle, n.mana, n.cycle, n.hit * kept)
    end
    line("DPS: at full mana. Mana only: what the regen alone keeps up. The unicorn's set is for beams and the core effects")
    line("(burn, jumps, frost) arent in the numbers.")
end


function Report.guards()
    title("Guards: seconds and mana to kill one, and its hits to kill 100 HP")
    line("%-30s %-18s %6s %6s %8s %7s %8s", "Player", "Guard", "Level", "HP", "Seconds", "Mana", "To kill")
    for i, setup in ipairs({
        {"Level 1, bare hands", 1, {}, {}},
        {"Level 1, Oak Wand", 1, {mainHand = wand("OakRod")}, {}},
        {"Level 5, copper wand", 5, {mainHand = wand("OakRod", "CopperCore")}, {"Damage"}},
        {"Level 10, gold wand", 10, {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Level 14, magmatic staff", 14, {mainHand = staff("LargeOakRod", "MagmaticCore")}, {"Damage", "Damage", "Damage"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, setup[2], {intelligence = 1, wisdom = 1})
        local n = castNumbers(Spell:new("Bullet", slots(setup[4])), creature(BASE_HP, leveled.stats, equipment(setup[3])))
        for j, guard in ipairs({{"Zombie", 1}, {"Zombie", 5}, {"FrostbittenZombie", 10}, {"FrostbittenZombie", 14}}) do
            local g = enemy(guard[1], guard[2], ENTITY_REGISTRY[guard[1]].hp, ZOMBIE_CONTACT_DAMAGE)
            local shots = math.ceil(g.hp / n.hit)
            line("%-30s %-18s %6d %6.0f %7.1fs %7.0f %8d", j == 1 and setup[1] or "", guard[1], guard[2], g.hp, shots * n.cycle, shots * n.mana, math.ceil(100 / g.touch))
        end
    end
end


function Report.unicorn()
    title("The Unicorn: seconds to beat it, a level 5 player")
    line("%-34s %6s %7s %9s %9s", "Setup", "Hit", "DPS", "Full mana", "Mana only")
    local full = {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}
    for i, setup in ipairs({
        {"Copper wand, Damage x2", {mainHand = wand("OakRod", "CopperCore")}, {"Damage", "Damage"}},
        {"Iron wand, Damage x2", {mainHand = wand("OakRod", "IronCore", "CopperMote")}, {"Damage", "Damage"}},
        {"Iron wand, Damage x6", {mainHand = wand("OakRod", "IronCore", "CopperMote")}, full},
        {"Iron staff, Damage x6", {mainHand = staff("LargeOakRod", "IronCore", "CopperMote")}, full},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 5, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local kept = n.hit * math.min(1 / n.cycle, c.manaBar.manaRegen / n.mana)
        line("%-34s %6.1f %7.1f %8.0fs %8.0fs", setup[1], n.hit, n.hit / n.cycle, UNICORN_HP * n.cycle / n.hit, UNICORN_HP / kept)
    end
    line("Every shot hitting, it is rarely so. Hits to kill 100 hp: charge %d, a beam's %d", math.ceil(100 / UNICORN_CHARGE_DAMAGE),
        math.ceil(100 / UNICORN_BEAM_DAMAGE))
end


function Report.castle()
    title("The castle: seconds to beat a knight and the Knight Lord, a level 7 player")
    line("%-26s %6s %7s %8s %8s %8s %9s", "Setup", "Hit", "DPS", "Shield", "Lancer", "Lord", "Mana only")
    local function knightHP(name)
        local knight = ENTITY_REGISTRY[name]
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, CASTLE_LEVEL, knight.build)
        local gear = {}
        for i, slot in ipairs(ARMOR_SLOTS) do
            for itemName, item in pairs(ITEM_REGISTRY) do
                if item.armor and item.armor.slot == slot.name and item.armor.set == "Iron" then
                    gear[slot.name] = {item = itemName, count = 1}
                end
            end
        end
        return creature(knight.hp, leveled.stats, equipment(gear), nil, CASTLE_LEVEL).hpBar.maxHP
    end
    local shield, lancer = knightHP("ShieldKnight"), knightHP("LanceKnight")
    for i, setup in ipairs({
        {"Iron wand, Damage", {mainHand = wand("OakRod", "IronCore")}, {"Damage"}},
        {"Gold wand, Damage x2", {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Gold staff, Damage x3", {mainHand = staff("LargeOakRod", "GoldCore")}, {"Damage", "Damage", "Damage"}},
        {"Gold wand, Damage x6", {mainHand = wand("OakRod", "GoldCore", "GoldMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
        {"Gold staff, Damage x6", {mainHand = staff("LargeOakRod", "GoldCore", "GoldMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 7, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local dps = n.hit / n.cycle
        local kept = n.hit * math.min(1 / n.cycle, c.manaBar.manaRegen / n.mana)
        line("%-26s %6.1f %7.1f %7.1fs %7.1fs %7.0fs %8.0fs", setup[1], n.hit, dps, shield / dps, lancer / dps, LORD_HP / dps, LORD_HP / kept)
    end
    line("A knight's armor isnt in the seconds. A raised shield makes them %.1f times as long", 1 / KNIGHT_SHIELD)
    line("Hits to kill 100 hp: bash %d, lance %d, the Lord's cleave %d, rush %d", math.ceil(100 / enemy("ShieldKnight", CASTLE_LEVEL, 1, KNIGHT_BASH_DAMAGE).touch),
        math.ceil(100 / enemy("LanceKnight", CASTLE_LEVEL, 1, LANCE_DAMAGE).touch), math.ceil(100 / LORD_CLEAVE_DAMAGE), math.ceil(100 / LORD_RUSH_DAMAGE))
end


function Report.golem()
    title("The Magma Golem: seconds to beat it, a level 10 player")
    line("%-34s %6s %7s %9s %9s", "Setup", "Hit", "DPS", "Full mana", "Mana only")
    local open = 0.36       -- Part of the fight its crust is open, measured over a minute of its attacks
    local through = open + (1 - open) * GOLEM_CRUST
    for i, setup in ipairs({
        {"Gold wand, Damage x2", {mainHand = wand("OakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Gold staff, Damage x2", {mainHand = staff("LargeOakRod", "GoldCore")}, {"Damage", "Damage"}},
        {"Gold staff, Damage x2, Frost", {mainHand = staff("LargeOakRod", "GoldCore")}, {"Damage", "Damage", "Frost"}},
        {"Oath wand, Damage x6", {mainHand = wand("LancewoodRod", "OathCore", "BannerMote")}, {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
    }) do
        local leveled = {stats = zeroStats()}
        Levels.setLevel(leveled, 10, {intelligence = 1, wisdom = 1})
        local c = creature(BASE_HP, leveled.stats, equipment(setup[2]))
        local n = castNumbers(Spell:new("Bullet", slots(setup[3])), c)
        local rate = 1 / n.cycle
        local kept = math.min(rate, c.manaBar.manaRegen / n.mana)
        line("%-34s %6.1f %7.1f %8.0fs %8.0fs", setup[1], n.hit, n.hit * rate, GOLEM_HP / (n.hit * rate * through),
            GOLEM_HP / (n.hit * kept * through))
    end
    line("Its crust is open %d%% of the time, so %d%% of all damage gets through. Every shot hitting.", open * 100, through * 100)
    line("Full mana: never running dry. Mana only: as fast as mana comes back. A real fight is between them.")
end


function Report.mages()
    title("Apprentice mages by level: with nothing, and with the best core their level can have")
    line("%-4s %-8s %6s %-7s %6s %6s %7s %8s", "Lvl", "Holds", "Chance", "Core", "Hit", "Bolts", "Cycle", "To kill")
    local class = ENTITY_REGISTRY.ApprenticeMage
    local order = {"WoodenCore", "CopperCore", "IronCore", "GoldCore"}
    for i, level in ipairs({1, 3, 6, 9, 13, 18}) do
        local pool, core = {}, nil
        for j, name in ipairs(Tools.partPool("core", level)) do
            pool[name] = true
        end
        for j, name in ipairs(order) do
            core = pool[name] and name or core
        end
        local chance = level >= MAGE_WAND_LEVEL and class.gearChance(class.holds, level) or 0
        for j, held in ipairs({{"nothing"}, {"wand", wand("OakRod", core), MAGE_WAND_LEVEL}, {"staff", staff("LargeOakRod", core), MAGE_STAFF_LEVEL}}) do
            if level >= (held[3] or 1) then
                local leveled = {stats = zeroStats()}
                Levels.setLevel(leveled, level, class.build)
                local c = creature(MAGE_HP, leveled.stats, equipment({mainHand = held[2]}), nil, level)
                c.element = "Fire"
                class.learnSpell(c)
                local spell, cs = c.spells[1], c.combatStats
                local hit = spell:getDamage(c)
                local cycle = math.max(spell:getCooldown(c), ENEMY_CAST_REST * cs.tool.cooldown)
                    + MagicCircle.timeline(spell, CAST_RING_TIME / cs.castSpeed, CAST_RUNE_TIME / cs.castSpeed).total
                line("%-4d %-8s %5.0f%% %-7s %6.1f %6.1f %6.2fs %8d", level, held[1], chance * 100,
                    held[2] and (core:gsub("Core", "")) or "-", hit, spell:getParams().count, cycle, math.ceil(BASE_HP / hit))
            end
        end
    end
    line("Hit: one bolt, no armor. Bolts: a cast on average. To kill: bolts that kill 100 HP.")
end


-- ----------------------------------------------------------------------------------------------------------------
local function dropsOf(item)
    -- Every enemy that drops it, with how many on average a kill gives
    local found = {}
    for name, class in pairs(ENTITY_REGISTRY) do
        if type(class) == "table" then
            for i, entry in ipairs(rawget(class, "loot") or {}) do
                if entry.item == item then
                    local avg = ((entry.min or 1) + (entry.max or entry.min or 1)) / 2 * (entry.chance or 1)
                    table.insert(found, {name = name, avg = avg})
                end
            end
        end
    end
    for size, list in pairs(rawget(ENTITY_REGISTRY.Slime, "LOOT") or {}) do
        for i, entry in ipairs(list) do
            if entry.item == item then
                table.insert(found, {name = size .. " slime", avg = ((entry.min or 1) + (entry.max or entry.min or 1)) / 2 * (entry.chance or 1)})
            end
        end
    end
    table.sort(found, function(a, b)
        if math.abs(a.avg - b.avg) > 1e-9 then return a.avg > b.avg end
        return #a.name < #b.name    -- On a tie the plain one(Zombie before FrostbittenZombie)
    end)
    return found
end


local function recipeOf(output)
    for i, r in ipairs(RECIPE_REGISTRY) do
        if r.output == output then return r end
    end
end


local function processOf(output)
    for i, p in ipairs(PROCESS_REGISTRY) do
        if p.output.item == output then return p end
    end
end


local CRAFTS = {"BoneHelmet", "BoneChestplate", "BoneLeggings", "BoneBoots", "GelRing", "GhoulCharm", "CinderCharm",
    "RimeCharm", "BlightCharm", "EchoCharm", "SiphonFocus", "ArcaneInk", "ThornCharm"}


function Report.kills()
    title("Kills to craft: average kills of the best enemy for each dropped material")
    line("%-16s %s", "Item", "Kills needed (one craft)")
    local total = {}
    for i, name in ipairs(CRAFTS) do
        local r = recipeOf(name)
        local parts = {}
        local function need(item, count)
            local p = processOf(item)
            if p ~= nil then
                return need(p.input.item, count * p.input.count / (p.output.count or 1))
            end
            local drops = dropsOf(item)
            if drops[1] then
                local kills = count / drops[1].avg
                table.insert(parts, string.format("%.0f %s (%g %s)", kills, drops[1].name, count, ITEM_REGISTRY[item].displayName or item))
                if name:match("^Bone") then total[drops[1].name] = (total[drops[1].name] or 0) + kills end
            end
        end
        if r then
            for j, input in ipairs(r.inputs) do
                if input.item then need(input.item, input.count / (r.count or 1)) end
            end
        end
        line("%-16s %s", ITEM_REGISTRY[name].displayName or name, #parts > 0 and table.concat(parts, ", ") or "nothing dropped")
    end
    for who, kills in pairs(total) do
        line("Whole Bone set: about %.0f %s kills", kills, who)
    end
end


-- ----------------------------------------------------------------------------------------------------------------
function Report.sustain()
    title("Sustain: Ghoul Charm, Thorn Charm and Siphon Focus against level 1 and 5 enemies")
    local plain = creature(BASE_HP, nil, equipment({}))
    line("%-22s %-4s %8s %8s %10s %10s", "Enemy", "Lvl", "Its hit", "Ghoul %", "Thorns", "Touches")
    for i, e in ipairs(ENEMIES) do
        for j, level in ipairs({1, 5}) do
            local n = enemy(e[1], level, e[2], e[3])
            local taken = n.touch * (1 - plain.combatStats.damageReduction)
            local thorns = taken * 0.5
            line("%-22s %-4d %8.1f %7.0f%% %10.1f %10d", j == 1 and e[1] or "", level, taken, 5 / taken * 100, thorns,
                e[4] == "arrow" and math.ceil(n.hp / thorns) or math.ceil(n.hp / thorns))
        end
    end
    line("Ghoul %%: a kill's 5 HP against one of its hits. Thorns: damage back per hit taken. Touches: hits it")
    line("has to land on the player for thorns alone to kill it(arrows: the archer, from range).")
    local base = creature(BASE_HP, nil, equipment({mainHand = wand("OakRod")}))
    local siphon = creature(BASE_HP, nil, equipment({mainHand = wand("OakRod"), offHand = "SiphonFocus"}))
    local n = castNumbers(Spell:new("Bullet", slots({})), siphon)
    local hits = math.min(1 / n.cycle, SIPHON_LIMIT)
    line("")
    line("Siphon Focus, Oak Wand: %.1f casts a second, so up to %.1f mana a second from hits, -4 regen", 1 / n.cycle, hits * 2)
    line("  Regen %.1f/s without it, %.1f/s with it plus hits: it pays off past %.0f%% of shots hitting", base.manaBar.manaRegen,
        siphon.manaBar.manaRegen + hits * 2, math.min(100, 4 / (hits * 2) * 100))
end


-- ----------------------------------------------------------------------------------------------------------------
-- Player builds: where a level's stat points go, by weight like an enemy build(Levels.setLevel)
local BUILDS = {
    {"Concentration", {concentration = 1}},
    {"Intelligence", {intelligence = 1}},
    {"Wisdom", {wisdom = 1}},
    {"Int + Con", {intelligence = 1, concentration = 1}},
    {"Spread caster", {intelligence = 1, concentration = 1, wisdom = 1, constitution = 1}},
}


function Report.levels()
    title("Levels and builds: an Oak Wand, a plain Bullet, against a zombie of the same level")
    line("%-14s %-4s %6s %6s %6s %6s %7s %6s %6s %7s", "Build", "Lvl", "Hit", "DPS", "Regen", "Mana", "Kept", "Kept%",
        "Burst", "Zombies")
    local spell = Spell:new("Bullet", slots({}))
    for i, build in ipairs(BUILDS) do
        for j, level in ipairs(LEVELS) do
            local stats = zeroStats()
            Levels.setLevel({stats = stats}, level, build[2])
            local c = creature(BASE_HP, stats, equipment({mainHand = wand("OakRod")}))
            local n = castNumbers(spell, c)
            local rate = 1 / n.cycle
            local regen, maxMana = c.manaBar.manaRegen, c.manaBar.maxMana
            local kept = math.min(rate, regen / n.mana)
            -- Seconds at full speed before the bar is empty(regen keeps coming in meanwhile), forever when it keeps up
            local drain = n.mana * rate - regen
            local burst = drain > 0 and maxMana / drain or math.huge
            local zombie = enemy("Zombie", level, ZOMBIE_HP, ZOMBIE_CONTACT_DAMAGE)
            local shots = math.ceil(zombie.hp / n.hit)
            line("%-14s %-4d %6.1f %6.1f %6.1f %6.0f %7.1f %5.0f%% %6s %7.1f", j == 1 and build[1] or "", level, n.hit,
                n.hit * rate, regen, maxMana, n.hit * kept, kept / rate * 100,
                burst == math.huge and "always" or string.format("%.1fs", burst), maxMana / (n.mana * shots))
        end
    end
    line("Kept%%: share of full speed mana keeps up forever. Burst: seconds at full speed from a full bar.")
    line("Zombies: zombies of the same level one full bar kills, every shot hitting.")
end


function Report.run()
    for i, part in ipairs({"setups", "enemies", "mages", "guards", "unicorn", "castle", "golem", "storm", "bossParts", "phoenix", "toad", "levels", "kills", "sustain"}) do
        local ok, err = pcall(Report[part])
        if not ok then
            print("Balance report: " .. part .. " failed: " .. tostring(err))
        end
    end
end

return Report
