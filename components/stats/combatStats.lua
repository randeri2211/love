local Equipments = require "items.equipments"
local Tools = require "items.tools"
local Statuses = require "magic.statuses"
local Elements = require "magic.elements"
local Meals = require "items.meals"
local Potions = require "items.potions"

local function clampValue(value, low, high)
    return math.max(low, math.min(high, value))
end

local function combatStats(entity)
    -- Strength - Makes worn armor sturdier(more defense from it), and a creature's touch hit harder
    -- Intelligence - Gives bonus magic damage and small max mana bonus
    -- Wisdom - Gives bonus max mana and slight cooldown reduction
    -- Concentration - Gives bonus mana regen and slight cooldown reduction
    -- Swiftness - Gives movement speed and jump height
    -- Constitution - Gives max hp and a little hp regen

    local combatStats = {}
    combatStats.cooldownReduction = 0

    -- The stats it works with: its own plus what its worn armor adds
    local stats = {}
    local effects = entity.equipment and Equipments.effects(entity.equipment)     -- Worked out once for all of them below
    local meal = effects ~= nil and entity.meal ~= nil and Meals.of(entity)
    if meal then
        table.insert(effects, meal.effect)      -- What it ate works like something it wears
    end
    local potion = effects ~= nil and entity.potion ~= nil and Potions.of(entity)
    if potion and potion.effect ~= nil then
        table.insert(effects, potion.effect)    -- And what it drank
    end
    local bonus = entity.equipment and Equipments.stats(entity.equipment, effects) or {}
    for stat, value in pairs(entity.stats) do
        stats[stat] = value + (bonus[stat] or 0)
    end
    combatStats.stats = stats
    combatStats.statBonus = bonus

    -- Armor defense blocks part of every hit(see Entity:damage), Strength makes the worn armor give more of it
    local armorDefense = entity.equipment and Equipments.defense(entity.equipment, effects) or 0
    combatStats.defense = armorDefense * math.max(0, 1 + STRENGTH_ARMOR * stats.strength)
    combatStats.damageReduction = Equipments.damageReduction(combatStats.defense)
    combatStats.touchScale = math.max(0, 1 + STRENGTH_TOUCH * stats.strength)  -- A creature's touch(see Entity:touchDamage)

    -- Element resistances: its own(entity.resistances) plus its armor, each blocks its element like defense blocks the rest
    combatStats.resistances = {}
    combatStats.resistReduction = {}
    local worn = entity.equipment and Equipments.resistances(entity.equipment, effects) or {}
    for i, info in ipairs(Elements.LIST) do
        local element = info.name
        local value = (entity.resistances and entity.resistances[element] or 0) + (worn[element] or 0)
        combatStats.resistances[element] = value
        combatStats.resistReduction[element] = Equipments.damageReduction(value)
    end

    -- Critical hits, gear can add to them later(the tanning table sets)
    combatStats.critChance = BASE_CRIT_CHANCE + (bonus.critChance or 0)
    combatStats.critMultiplier = CRIT_MULTIPLIER + (bonus.critDamage or 0)

    -- The wand or staff in the hands: the dig cap and what it does to every spell(see items/tools, Spell:shoot)
    combatStats.tool = Tools.effect(entity.equipment)
    combatStats.digCap = combatStats.tool.digCap

    -- Fallback for saves made before base values existed
    entity.hpBar.baseMaxHP = entity.hpBar.baseMaxHP or BASE_HP
    entity.hpBar.baseRegen = entity.hpBar.baseRegen or entity.hpBar.regen
    entity.manaBar.baseMaxMana = entity.manaBar.baseMaxMana or BASE_MANA
    entity.manaBar.baseManaRegen = entity.manaBar.baseManaRegen or BASE_MANA_REGEN
    entity.movement.baseMaxSpeed = entity.movement.baseMaxSpeed or BASE_MOVE_SPEED
    entity.movement.baseJumpHeight = entity.movement.baseJumpHeight or BASE_JUMP_HEIGHT

    -- A creature with a level is tougher and hits harder with every one(see Enemy.scales)
    local past = entity.scales and (entity.level or 1) - 1 or 0
    combatStats.touchScale = combatStats.touchScale * (1 + ENEMY_LEVEL_HIT * past)

    -- Remember hp and mana percentages so changing the max keeps the same ratio
    local hpPercent = entity.hpBar.currentHP / entity.hpBar.maxHP
    local manaPercent = entity.manaBar.currentMana / entity.manaBar.maxMana


    -- Intelligence
    local intelligenceMagicDamageModifier = 0.05
    combatStats.magicDamage = 1 + intelligenceMagicDamageModifier * stats.intelligence

    local intelligenceComplexityModifier = 2
    combatStats.maxComplexity = BASE_MAX_COMPLEXITY + intelligenceComplexityModifier * stats.intelligence + combatStats.tool.complexity

    -- Wisdom
    local wisdomMaxManaModifier = WISDOM_MANA
    entity.manaBar.maxMana = entity.manaBar.baseMaxMana + wisdomMaxManaModifier * stats.wisdom

    local wisdomCooldownReductionModifier = 0.01
    combatStats.cooldownReduction = combatStats.cooldownReduction + wisdomCooldownReductionModifier * stats.wisdom

    -- Concentration
    local concentrationManaRegenModifier = 1
    entity.manaBar.manaRegen = entity.manaBar.baseManaRegen + concentrationManaRegenModifier * stats.concentration
        + combatStats.tool.manaRegen    -- Wands help keep up with fast casting

    -- Cast speed, how fast cast circles build(see magic/playerCasting), gear can add to it later
    combatStats.castSpeed = math.max(MIN_CAST_SPEED, 1 + CONCENTRATION_CAST_SPEED * stats.concentration + (bonus.castSpeed or 0))

    local concentrationCooldownReductionModifier = 0.01
    combatStats.cooldownReduction = combatStats.cooldownReduction + concentrationCooldownReductionModifier * stats.concentration

    -- Swiftness
    local swiftnessMovespeedModifier = TILE_SIZE * 0.1
    entity.movement.maxSpeed = entity.movement.baseMaxSpeed + swiftnessMovespeedModifier * stats.swiftness

    local swiftnessJumpHeightModifier = TILE_SIZE * 0.1
    entity.movement.jumpHeight = entity.movement.baseJumpHeight + swiftnessJumpHeightModifier * stats.swiftness

    -- Constitution
    local constitutionMaxHPModifier = CONSTITUTION_HP
    entity.hpBar.maxHP = entity.hpBar.baseMaxHP + constitutionMaxHPModifier * stats.constitution + (bonus.hp or 0)
    entity.hpBar.maxHP = entity.hpBar.maxHP * (1 + ENEMY_LEVEL_HP * past) * (entity.hpPart or 1)      -- hpPart: the Knight Lord's own knights
    entity.hpBar.regen = entity.hpBar.baseRegen + CONSTITUTION_HP_REGEN * stats.constitution + (bonus.hpRegen or 0)

    -- Shields(see items/offHands): a chance to block a whole hit, and a tome's mana shield(see Player:updateShield)
    combatStats.blockChance = math.min(bonus.block or 0, 0.75)
    combatStats.manaShield = entity.equipment and Equipments.manaShield(entity.equipment, effects)
    combatStats.perks = entity.equipment and Equipments.perks(entity.equipment, effects) or {}     -- See Player:perk
    combatStats.echoSight = entity.equipment ~= nil and Equipments.has(entity.equipment, "echoSight", effects)   -- Read every frame(see Enemies:drawEcho)

    -- Clamp values(negative stats can only lower values down to these minimums)
    combatStats.cooldownReduction = clampValue(combatStats.cooldownReduction, MIN_COOLDOWN_REDUCTION, MAX_COOLDOWN_REDUCTION)
    combatStats.maxComplexity = math.max(combatStats.maxComplexity, MIN_MAX_COMPLEXITY)
    entity.hpBar.regen = math.max(entity.hpBar.regen, 0)
    entity.manaBar.manaRegen = math.max(entity.manaBar.manaRegen, 0)
    entity.hpBar.maxHP = math.max(entity.hpBar.maxHP, 1)
    entity.manaBar.maxMana = math.max(entity.manaBar.maxMana, 1)
    entity.movement.maxSpeed = math.max(entity.movement.maxSpeed, entity.movement.baseMaxSpeed / 10)
    entity.movement.jumpHeight = math.max(entity.movement.jumpHeight, entity.movement.baseJumpHeight / 10)

    entity.movement.jumpHeight = entity.movement.jumpHeight * math.sqrt(combatStats.perks.jump or 1)     -- A speed, the height grows with its square

    -- What every spell gets multiplied by, the stats and the wand or staff together
    -- Spells(Spell:getDamage, getCooldown, getManaCost) and the character screen both read these
    -- Trinkets, the focus and set bonuses change casting too(see Equipments.casting)
    local casting = entity.equipment and Equipments.casting(entity.equipment, effects) or {manaCost = 1, cooldown = 1, complexity = 0, manaRegen = 0, castSlots = 0, spells = {}}
    combatStats.castSlots = casting.castSlots     -- Casts it can run at once past the first(see magic/playerCasting)
    combatStats.gearEvents = casting.events       -- What the gear does on a hit, a kill or being hurt(see magic/gearEvents)
    combatStats.spellMods = casting.spells      -- Changes to the spells cast, by form(see Spell:shoot)
    for i, mod in ipairs(combatStats.tool.spells or {}) do
        table.insert(combatStats.spellMods, mod)    -- And the ones of the wand or staff's parts(a Slime Core)
    end
    combatStats.maxComplexity = combatStats.maxComplexity + casting.complexity
    entity.manaBar.manaRegen = math.max(0, entity.manaBar.manaRegen + casting.manaRegen)  -- Gear can lower it(Siphon Focus), never below 0
    if entity.weakness ~= nil then
        entity.manaBar.manaRegen = entity.manaBar.manaRegen * DEATH_WEAK_REGEN     -- It died a moment ago(see world_utils/deathRules)
    end
    combatStats.spellDamage = combatStats.magicDamage * combatStats.tool.damage * (combatStats.perks.power or 1)
        * (entity.scales and ENEMY_SPELL_DAMAGE * (1 + ENEMY_LEVEL_SPELL * past) or 1)
    combatStats.spellCooldown = (1 - combatStats.cooldownReduction) * combatStats.tool.cooldown * casting.cooldown
    combatStats.spellManaCost = combatStats.tool.manaCost * casting.manaCost

    -- Buffs from Self spells on it go on top of the stats(a Self effect marks the stats dirty when it starts and ends)
    entity.movement.maxSpeed = entity.movement.maxSpeed * entity:selfBuff("haste") * (combatStats.perks.pace or 1) * Statuses.speedFactor(entity)    -- Frost slows
    if entity.mire ~= nil then      -- So does standing in bog(see Entity:updateMire)
        entity.movement.maxSpeed = entity.movement.maxSpeed * entity.mire.speed
        entity.movement.jumpHeight = entity.movement.jumpHeight * entity.mire.jump
    end
    combatStats.gravityScale = entity:selfBuff("lightness")    -- Below 1 jumps higher and falls slower

    -- Apply the remembered percentages to the new max values
    entity.hpBar.currentHP = hpPercent * entity.hpBar.maxHP
    entity.manaBar.currentMana = manaPercent * entity.manaBar.maxMana

    return combatStats
end

return combatStats