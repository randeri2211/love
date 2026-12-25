local Rune = require "runes.rune"
local Elements = require "magic.elements"
local SpellLook = require "magic.spellLook"
local Crit = require "magic.crit"
local Tending = require "magic.tending"
local ManaNetwork = require "world_utils.manaNetwork"

local Spell = {}

function Spell:new(core, slots)
    -- A spell is a magic circle, the core is the form rune name in the center
    -- and slots are the runes in the ring around it(clockwise from the top, see readSlot)
    local spell = {}
    setmetatable(spell,self)
    self.__index = self
    spell.core = core
    spell.coreDrawing = nil  -- Player drawing of the form rune, nil when it wasnt drawn
    spell.slots = slots or {}
    spell.dirty = true      -- Compile on first use
    return spell
end


-- Ink: every rune is written with its own ink(drawing.ink, see items/inks), what multiplies its strength
-- A rune placed in the editor is pending(drawing.pending) until the spell is written with an ink, then it gets that ink
-- Runes without ink, and runes that werent drawn, count as DEFAULT_INK
function Spell.inkPower(drawing)
    local item = ITEM_REGISTRY[drawing and drawing.ink or DEFAULT_INK]
    return item and item.ink or 1
end


function Spell:drawings()
    -- Every drawing of the spell, its form's and its runes', child circles too
    local list = {}
    if self.coreDrawing ~= nil then
        table.insert(list, self.coreDrawing)
    end
    for i, slot in ipairs(self.slots) do
        local runeName, child, drawing = self:readSlot(slot)
        if drawing ~= nil then
            table.insert(list, drawing)
        end
        if child ~= nil then
            for j, d in ipairs(child:drawings()) do
                table.insert(list, d)
            end
        end
    end
    return list
end


function Spell:writeInk(ink)
    -- The pending runes get the ink, the ones written before keep theirs. Returns how many got it
    local written = 0
    for i, drawing in ipairs(self:drawings()) do
        if drawing.pending then
            drawing.ink, drawing.pending = ink, nil
            written = written + 1
        end
    end
    self:markDirty()
    return written
end


function Spell:clearInk()
    -- Every rune back to no ink(a copy of a spell, ink isnt copied for free)
    for i, drawing in ipairs(self:drawings()) do
        drawing.ink = nil
    end
    self:markDirty()
end


function Spell:hasPending()
    for i, drawing in ipairs(self:drawings()) do
        if drawing.pending then
            return true
        end
    end
    return false
end


function Spell:markDirty()
    -- Recompile it and every child circle
    self.dirty = true
    for i, slot in ipairs(self.slots) do
        local runeName, child = self:readSlot(slot)
        if child ~= nil then
            child:markDirty()
        end
    end
end


function Spell.isBlocked(formName, runeName)
    -- True when the rune has no effect for this form(see Rune:worksWith)
    -- A form with an allows list only takes the modifiers on it(a Block), triggers always work
    local rune = RUNE_REGISTRY[runeName]
    local form = RUNE_REGISTRY[formName]
    if rune ~= nil and form ~= nil and form.allows ~= nil and rune.kind == "modifier" and not form.allows[runeName] then
        return true
    end
    return rune ~= nil and not rune:worksWith(formName)
end


function Spell:elementsBefore(index)
    -- The elements that count in the slots before this one, {name = true}, and how many
    local found, count = {}, 0
    for i = 1, index - 1 do
        local name = self:readSlot(self.slots[i])
        local rune = name and RUNE_REGISTRY[name]
        if rune and rune.element ~= nil and not found[name] and count < MAX_CIRCLE_ELEMENTS
            and not Spell.isBlocked(self.core, name) then
            found[name] = true
            count = count + 1
        end
    end
    return found, count
end


function Spell:isExtraElement(index)
    -- True for an element rune that does nothing here: its element is already earlier in the circle, or the circle has
    -- its MAX_CIRCLE_ELEMENTS. It stays drawn, inactive like a rune the form blocks
    local name = self:readSlot(self.slots[index])
    local rune = name and RUNE_REGISTRY[name]
    if not rune or rune.element == nil then     -- An empty slot is false in the editor, not nil
        return false
    end
    local found, count = self:elementsBefore(index)
    return found[name] == true or count >= MAX_CIRCLE_ELEMENTS
end


function Spell:readSlot(slot)
    -- A slot is a rune name("Speed"), or a table with the rune name, the trigger child circle(nil for modifiers)
    -- and the player drawing of the rune({"OnHit", childSpell, drawing = {quality, marks, strokes}})
    if type(slot) == "table" then
        return slot[1], slot[2] or nil, slot.drawing
    end
    return slot, nil, nil
end


-- Drawings are saved as plain numbers, strokes flattened to x1, y1, x2, y2... and rounded to keep saves small
local function drawingToData(drawing)
    if drawing == nil then
        return nil
    end
    local strokes = {}
    for i, stroke in ipairs(drawing.strokes or {}) do
        local flat = {}
        for j, point in ipairs(stroke) do
            table.insert(flat, math.floor(point[1] * 1000 + 0.5) / 1000)
            table.insert(flat, math.floor(point[2] * 1000 + 0.5) / 1000)
        end
        table.insert(strokes, flat)
    end
    return {quality = drawing.quality, marks = drawing.marks, strokes = strokes, ink = drawing.ink}     -- Pending isnt saved
end


local function drawingFromData(data, rune)
    -- Bad or missing drawings load as nil, the rune then works at full strength like an undrawn rune
    -- The marks are checked by the rune that read them, so an edited save cant ask for 99 projectiles
    if rune == nil or type(data) ~= "table" or type(data.quality) ~= "number" then
        return nil
    end
    local strokes = {}
    for i, flat in ipairs(type(data.strokes) == "table" and data.strokes or {}) do
        local stroke = {}
        for j = 1, #flat - 1, 2 do
            if type(flat[j]) == "number" and type(flat[j + 1]) == "number" then
                table.insert(stroke, {flat[j], flat[j + 1]})
            end
        end
        table.insert(strokes, stroke)
    end
    local marks = nil
    if rune.checkMarks ~= nil and type(data.marks) == "table" then
        marks = rune:checkMarks(data.marks)
    end
    -- An ink that isnt an ink item anymore counts as no ink
    local ink = type(data.ink) == "string" and ITEM_REGISTRY[data.ink] ~= nil and ITEM_REGISTRY[data.ink].ink ~= nil and data.ink or nil
    return {quality = math.max(0, math.min(1, data.quality)), marks = marks, strokes = strokes, ink = ink}
end


function Spell:compile(depth)
    -- Turns the circle into a flat params table the form can use
    depth = depth or 1
    local formRune = RUNE_REGISTRY[self.core]
    -- Shared base params first, then the form own values on top
    local params = {}
    for key, value in pairs(BASE_SPELL_PARAMS) do
        params[key] = value
    end
    for key, value in pairs(formRune:defaults()) do
        params[key] = value
    end
    params.form = formRune.form
    -- A well drawn form hits harder(see Rune.strength), its ink makes it stronger or weaker
    params.damage = params.damage * Rune.strength(self.coreDrawing and self.coreDrawing.quality) * Spell.inkPower(self.coreDrawing)
    params.complexity = formRune.complexity
    params.manaCost = formRune.manaCost
    -- Marks drawn around the form(the aim arrow), before the modifiers so they build on them
    local coreMarks = self.coreDrawing and self.coreDrawing.marks
    if coreMarks ~= nil then
        if formRune.applyMarks ~= nil then
            formRune:applyMarks(params, formRune:settings(coreMarks))
        end
        if formRune.markCost ~= nil then
            local complexity, mana = formRune:markCost(coreMarks)
            params.complexity = params.complexity + complexity
            params.manaCost = params.manaCost + mana
        end
    end
    params.triggers = {}    -- Child spells by event name, e.g. triggers.onHit = {childSpell}
    local colors = {formRune.color}

    -- Runes act on each other first: every rune starts with its own settings(Split count and fan),
    -- then runes with affects change the settings of every rune after them in the flow(Focus narrows a later Split)
    -- Runes the form blocks stay in the circle but do nothing and cost nothing
    local settings = {}
    for i, slot in ipairs(self.slots) do
        local runeName, _, drawing = self:readSlot(slot)
        local rune = runeName and RUNE_REGISTRY[runeName]
        if rune and not Spell.isBlocked(self.core, runeName) and not self:isExtraElement(i) then
            settings[i] = rune:settings(drawing and drawing.marks)
        end
    end
    for i, slot in ipairs(self.slots) do
        local runeName, _, drawing = self:readSlot(slot)
        local rune = settings[i] and RUNE_REGISTRY[runeName]
        if rune and rune.affects ~= nil then
            local strength = Rune.strength(drawing and drawing.quality) * Spell.inkPower(drawing)
            for j = i + 1, #self.slots do
                local target = settings[j] and RUNE_REGISTRY[self:readSlot(self.slots[j])]
                -- An "element" entry changes every element rune(Damage before Fire burns hotter)
                local affect = target and (rune.affects[target.name] or (target.element ~= nil and rune.affects.element or nil))
                if affect ~= nil then
                    affect(settings[j], strength)
                end
            end
        end
    end

    -- Then every rune applies to the spell(empty slots are false)
    for i, slot in ipairs(self.slots) do
        local runeName, childSpell, drawing = self:readSlot(slot)
        local rune = runeName and RUNE_REGISTRY[runeName]
        if settings[i] then
            -- Runes that acted on other runes still apply to the spell too
            if rune.kind == "modifier" then
                rune:apply(params, self.core, drawing and drawing.quality, settings[i], Spell.inkPower(drawing))
            elseif rune.kind == "trigger" and childSpell ~= nil then
                if depth < MAX_SPELL_DEPTH then
                    -- Child complexity counts toward this spell, the child mana is paid when the trigger happens
                    local childParams = childSpell:compile(depth + 1)
                    params.complexity = params.complexity + childParams.complexity
                    params.triggers[rune.event] = params.triggers[rune.event] or {}
                    table.insert(params.triggers[rune.event], childSpell)
                else
                    print("Spell too deep, ignoring "..runeName.." trigger")
                end
            end
            params.complexity = params.complexity + rune.complexity
            params.manaCost = params.manaCost + rune.manaCost
            -- Marks drawn around the rune cost extra(more projectiles from Split arrows)
            if drawing ~= nil and drawing.marks ~= nil and rune.markCost ~= nil then
                local complexity, mana = rune:markCost(drawing.marks)
                params.complexity = params.complexity + complexity
                params.manaCost = params.manaCost + mana
            end
            table.insert(colors, rune.color)
            params.look = SpellLook.add(params.look, rune.look)     -- What it does to the shape of the spell
        end
    end

    -- Form and rune scales on the totals(rounded so the editor shows clean numbers)
    -- Child complexity is already inside the total, so a discount here covers the children too
    params.manaCost = math.floor(params.manaCost * params.manaScale * 10 + 0.5) / 10
    params.complexity = math.floor(params.complexity * params.complexityScale + 0.5)

    -- Blend all rune colors into the spell color
    params.color = {0, 0, 0, 1}
    for i, color in ipairs(colors) do
        for c = 1, 3 do
            params.color[c] = params.color[c] + color[c] / #colors
        end
    end

    self.params = params
    self.dirty = false
    return params
end


function Spell:getParams()
    -- Only recompile when the circle changed
    if self.dirty then
        self:compile()
    end
    return self.params
end


function Spell:toData()
    -- Plain data for saving: rune names with their drawings, triggers hold their child circle data
    local slots = {}
    for i = 1, SPELL_SLOTS do
        local runeName, childSpell, drawing = self:readSlot(self.slots[i])
        if not runeName then
            slots[i] = false
        else
            slots[i] = {runeName, childSpell and childSpell:toData() or false, drawing = drawingToData(drawing)}
        end
    end
    return {core = self.core, coreDrawing = drawingToData(self.coreDrawing), slots = slots}
end


function Spell.fromData(data, depth)
    -- Rebuilds a spell from saved data, checking every name against the rune registry
    -- so runes that dont exist anymore become empty slots and an unknown form becomes a Bullet
    depth = depth or 1
    local core, coreDrawing = data.core, nil
    if RUNE_REGISTRY[core] == nil or RUNE_REGISTRY[core].kind ~= "form" then
        core = "Bullet"
    else
        coreDrawing = drawingFromData(data.coreDrawing, RUNE_REGISTRY[core])
    end

    local slots = {}
    for i = 1, SPELL_SLOTS do
        -- Older saves have plain rune names and {trigger, child} without drawings
        local slot = data.slots and data.slots[i]
        local runeName, childData, drawingData = slot, nil, nil
        if type(slot) == "table" then
            runeName, childData, drawingData = slot[1], slot[2], slot.drawing
        end
        runeName = RUNE_RENAMES[runeName] or runeName     -- Saves from before a rune was renamed
        local rune = type(runeName) == "string" and RUNE_REGISTRY[runeName] or nil
        local drawing = drawingFromData(drawingData, rune)

        if rune == nil or rune.kind == "form" then
            slots[i] = false
        elseif rune.kind == "trigger" then
            -- Triggers need their child circle, and nesting stops at the depth limit
            if type(childData) == "table" and depth < MAX_SPELL_DEPTH then
                slots[i] = {runeName, Spell.fromData(childData, depth + 1), drawing = drawing}
            else
                slots[i] = false
            end
        else
            slots[i] = {runeName, nil, drawing = drawing}
        end
    end
    local spell = Spell:new(core, slots)
    spell.coreDrawing = coreDrawing
    return spell
end


function Spell:setSlots(slots)
    -- Changes the ring runes and marks the spell for recompiling
    self.slots = slots
    self.dirty = true
end


function Spell:getMaxComplexity(caster)
    if caster.combatStats ~= nil then
        return caster.combatStats.maxComplexity
    end
    return BASE_MAX_COMPLEXITY
end


function Spell.multipliers(caster)
    -- What the caster stats and wand or staff do to every spell(see CombatStats), casters without combat stats cast plainly
    -- Returns damage, cooldown, mana cost
    local combat = caster.combatStats
    if combat == nil then
        return 1, 1, 1
    end
    return combat.spellDamage, combat.spellCooldown, combat.spellManaCost
end


function Spell:getCooldown(caster)
    -- More complex spells take longer to cast again, cooldown reduction and the tool change it
    local params = self:getParams()
    local damage, cooldown = Spell.multipliers(caster)
    return params.complexity * COOLDOWN_PER_COMPLEXITY * params.cooldownScale * cooldown
end


function Spell.toolEffect(caster)
    -- What the caster wand or staff does to spells(see items/tools), casters without combat stats cast plainly
    return caster.combatStats and caster.combatStats.tool or {damage = 1, cooldown = 1, manaCost = 1, knockback = 0, manaRegen = 0}
end


function Spell:getDamage(caster)
    -- Damage a cast deals for this caster: the compiled damage, its magic damage stat and its wand or staff
    -- The spell editor shows this too, so what it says is what lands
    local damage = Spell.multipliers(caster)
    return self:getParams().damage * damage
end


function Spell:getManaCost(caster)
    -- Mana a cast takes from this caster, the tool can make it cheaper(rounded like the compiled cost)
    local damage, cooldown, manaCost = Spell.multipliers(caster)
    return math.floor(self:getParams().manaCost * manaCost * 10 + 0.5) / 10
end


function Spell:cooldownLeft()
    -- Seconds until the spell can be cast again, in game time so pausing freezes it
    -- Loading a world makes a new spells clock, cooldowns from the old one dont count
    if self.cooldownClock ~= spells or self.cooldownEnd == nil then
        return 0
    end
    return math.max(0, self.cooldownEnd - spells.time)
end


function Spell:canCast(caster)
    -- Returns true, or false and the reason("complexity", "cooldown", "mana")
    local params = self:getParams()
    if params.complexity > self:getMaxComplexity(caster) then
        return false, "complexity"
    end
    if self:cooldownLeft() > 0 then
        return false, "cooldown"
    end
    if ManaNetwork.available(caster) < self:getManaCost(caster) then
        return false, "mana"
    end
    return true
end


function Spell.facingDirection(params, side)
    -- The Recoil arrow direction for something facing side(1 right, -1 left), nil when there is no arrow
    -- The arrow is drawn as if facing right: up stays up and forward follows the side
    if params.recoilDirX == 0 and params.recoilDirY == 0 then
        return nil
    end
    return params.recoilDirX * side, params.recoilDirY
end


function Spell:shoot(caster, x, y, dirX, dirY, triggered, target)
    -- Casts the spell from x, y in the dirX, dirY direction(defaults to the caster aiming at the mouse)
    -- triggered is true for child spells, their complexity and cooldown were checked with the parent
    local params = self:getParams()

    if triggered then
        -- Child spells still pay their own mana, and fizzle without enough
        if ManaNetwork.available(caster) < self:getManaCost(caster) then
            return
        end
    else
        if not self:canCast(caster) then
            return
        end
    end

    -- Default origin and direction
    local defaultOrigin = x == nil or y == nil
    if defaultOrigin then
        x, y = caster.body:getWorldCenter()
    end
    if dirX == nil or dirY == nil then
        -- A player aims at the point its command aims at(see entities/playerInput), the mouse without one
        local command = caster.command
        local mx, my
        if command ~= nil and command.aimX ~= nil then
            mx, my = command.aimX, command.aimY
        else
            mx, my = mouseToLove()
        end
        dirX, dirY = mx - x, my - y
    end
    local dirSize = math.sqrt(dirX^2 + dirY^2)
    dirX, dirY = dirX / dirSize, dirY / dirSize

    -- Aim arrow drawn around the form turns the shot from the aim(triggered children turn from their own direction)
    -- Mirrored when aiming left, so an arrow pointing up always shoots higher
    if params.aimOffset ~= nil and params.aimOffset ~= 0 then
        local offset = dirX < 0 and -params.aimOffset or params.aimOffset
        dirX, dirY = dirX * math.cos(offset) - dirY * math.sin(offset), dirX * math.sin(offset) + dirY * math.cos(offset)
    end

    -- Casters with hands cast from between them instead of their center(triggered children keep their hit point)
    if defaultOrigin and caster.castOrigin ~= nil then
        x, y = caster:castOrigin(dirX, dirY)
    end

    -- Forms that need room to appear(a Block) can refuse the cast here, before the mana and the cooldown are paid
    local placement = nil
    if params.form.place ~= nil then
        placement = params.form.place(caster, params, x, y, dirX, dirY, triggered)
        if placement == nil then
            return
        end
    end
    if not triggered then
        self.cooldownEnd = spells.time + self:getCooldown(caster)
        self.cooldownClock = spells
    end
    -- Every few casts one is free(a Metronome's freeCast), the spells it triggers and a held beam still pay
    local free = false
    local every = not triggered and caster.perk ~= nil and caster:perk("freeCast")
    if every then
        caster.castsMade = (caster.castsMade or 0) + 1
        free = caster.castsMade % every == 0
    end
    ManaNetwork.pay(caster, free and 0 or self:getManaCost(caster))     -- The player's batteries pay first(see world_utils/manaNetwork)

    -- The caster goes with the circle of casts it makes, so other computers raise its hands too(see network/spellSync)
    spells:addCircle(self, x, y, dirX, dirY, caster.castBuilt, not triggered and caster or nil)

    -- The caster raises their hands toward the cast(only for casts they make, not triggered children)
    if not triggered and caster.castAt ~= nil then
        caster:castAt(dirX, dirY)
    end

    -- Recoil pushes the caster away from the aim, or the way an arrow on Recoil points, only for casts the caster makes
    -- Rapid fire forms push less per cast so holding them pushes about as hard
    if not triggered and params.recoil > 0 and caster.push ~= nil then
        local strength = params.recoil * RECOIL_SPEED * params.cooldownScale
        local pushX, pushY = Spell.facingDirection(params, dirX < 0 and -1 or 1)
        if pushX == nil then
            pushX, pushY = -dirX, -dirY
        end
        caster:push(pushX * strength, pushY * strength)
    end

    -- Params for this cast only, reads everything else from the compiled params
    -- triggered tells forms the cast came from a trigger(like an Area centering on the hit point)
    -- target is what a trigger happened to, Self spells go on it(see Spells:trigger)
    -- The caster stats and the wand or staff make it stronger or weaker(see getDamage), the tool adds its knockback
    local tool = Spell.toolEffect(caster)
    -- channel makes a laser held: it stays while the caster holds the cast(see magic/playerCasting and Laser:updateHeld)
    -- holdCost multiplies what a held laser pays every interval(a Unicorn Horn Rod lowers it, see items/wandParts)
    local castParams = setmetatable({damage = self:getDamage(caster), knockback = params.knockback + tool.knockback, holdCost = 1,
        triggered = triggered == true, target = target, channel = not triggered and caster.channelCast == true,
        placement = placement, spell = self}, {__index = params})
    Spell.applyMods(castParams, self.core, caster)

    self:spawnVolley(caster, castParams, x, y, dirX, dirY)

    -- Repeat, more volleys in a row the same way, already paid for in the mana cost
    -- Casts the caster made follow their hands, triggered ones stay where they were triggered
    -- A held laser is one long cast, it doesnt repeat
    for shot = 2, castParams.channel and 1 or params.repeats do
        spells:schedule((shot - 1) * REPEAT_DELAY, function()
            local shotX, shotY = x, y
            if defaultOrigin and caster.castOrigin ~= nil then
                shotX, shotY = caster:castOrigin(dirX, dirY)
            end
            self:spawnVolley(caster, castParams, shotX, shotY, dirX, dirY)
        end)
    end
end


function Spell.applyMods(castParams, form, caster)
    -- What the caster wears changes the cast(trinkets, a focus, set bonuses, see Equipments.casting):
    -- every modifier for this form(or any form) multiplies and adds to one param, when names a param it needs above
    -- a value first(above, 0 by default), so a Fire focus only changes spells with Fire
    -- A modifier with main changes only the main circle, not the spells it triggers(a Slime Core)
    local mods = caster.combatStats and caster.combatStats.spellMods
    for i, mod in ipairs(mods or {}) do
        if (mod.form == nil or mod.form == form) and not (mod.main and castParams.triggered) then
            local need = mod.when == nil or (castParams[mod.when] or 0) > (mod.above or 0)
            local value = castParams[mod.param]
            if need and type(value) == "number" then
                castParams[mod.param] = value * (mod.mult or 1) + (mod.add or 0)
            end
        end
    end
end


function Spell:spawnVolley(caster, castParams, x, y, dirX, dirY)
    -- Spawns every projectile of one cast
    -- The count can be decimal(a weak Split, see Rune.LINEAR_PARAMS): the whole part always fires, the rest is the chance
    -- of one more, rolled again for every volley(Repeat)
    -- A held laser lasts, a roll at the start would decide the whole hold, so it gets the extra beam every time instead,
    -- as strong and wide as the rest(1.56 is a full beam and one at 56%)
    castParams.baseCount = castParams.baseCount or castParams.count
    local base = castParams.baseCount
    local whole = math.floor(base)
    local partial = 1
    if castParams.channel and base > whole then
        castParams.count, partial = whole + 1, base - whole
    else
        castParams.count = whole + ((love.math.random() < base - whole) and 1 or 0)
    end
    for i = 1, castParams.count do
        -- Spread is the total fan width, projectiles are spaced evenly from one edge to the other
        local angle = 0
        if castParams.count > 1 then
            angle = -castParams.spread / 2 + (i - 1) * castParams.spread / (castParams.count - 1)
        end

        -- Rotate the aim direction by the angle
        local dx = dirX * math.cos(angle) - dirY * math.sin(angle)
        local dy = dirX * math.sin(angle) + dirY * math.cos(angle)

        local instance = castParams.form:new(caster, castParams, x, y, dx, dy)
        if instance ~= nil then
            instance.spell = self   -- So triggers can find their child spells
            if i == castParams.count and partial < 1 then
                -- The partial beam of a held laser
                instance.damage = instance.damage * partial
                instance.width = instance.width * math.max(0.35, partial)
            end
            instance.knockback = castParams.knockback   -- How hard its hits shove(see Form:hit)
            instance.digCap = caster.combatStats and caster.combatStats.digCap    -- Hardest block it can damage(see Form:digReach)
            instance.digs = castParams.digs
            -- The caster crit chance, every hit rolls(see magic/crit)
            instance.critChance, instance.critMultiplier = Crit.from(caster)
            -- Elements it carries to its hits and shows while it flies(see magic/elements)
            instance.elements = Elements.of(castParams)
            instance.elementParams = instance.elements and Elements.pick(castParams)
            instance.tends = Tending.of(castParams, caster, instance.elements)      -- What it does to crops
            instance.look, instance.lookSeed = castParams.look, love.math.random() * 100     -- See magic/spellLook
            instance.lookKind, instance.prism = self.lookKind, self.prism      -- A boss's own looks
            instance.color = self.lookColor or instance.color
            instance.glow = castParams.glow     -- Light runes, how bright a light it is(see Form:light)
            -- Sent off by a mana block(its onHit or onExpire), it passes through that block(see Form:isCaster)
            instance.fromBlock = castParams.form.sourceBlock(castParams)
            if castParams.channel and instance.hold ~= nil then
                -- A held laser: it follows the aim at its angle in the fan, hits each thing once per cooldown,
                -- costs the spell mana once per cooldown and pushes like a cast every time(Recoil)
                local spell, params = self, castParams
                instance:hold(angle, self:getCooldown(caster), self:getManaCost(caster) * params.holdCost, function(aimX, aimY)
                    if params.recoil > 0 and caster.push ~= nil then
                        local strength = params.recoil * RECOIL_SPEED * params.cooldownScale
                        local pushX, pushY = Spell.facingDirection(params, aimX < 0 and -1 or 1)
                        if pushX == nil then
                            pushX, pushY = -aimX, -aimY
                        end
                        caster:push(pushX * strength, pushY * strength)
                    end
                end)
                caster.channel = caster.channel or {}
                table.insert(caster.channel, instance)
            end
            local t = {}
            t.spell = self
            t.instance = instance
            table.insert(spells.spells, t)
        end
    end
end

return Spell
