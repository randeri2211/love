local Spellbooks = require "magic.spellbooks"
local Items = require "items.items"
local Levels = require "components.stats.levels"
local Meals = require "items.meals"
local Potions = require "items.potions"
local DeathRules = require "world_utils.deathRules"
local Lighting = require "world_utils.lighting"
local Theme = require "ui.theme"

local Hud = {}

-- Layout
local MARGIN = 20
local BAR_W = 260
local BAR_H = 16
local GAP = 6
local COOLDOWN_H = 4
local HOTBAR_CELL = 44
local OVERHEAD_W = TILE_SIZE * 1.4  -- Hp bar over enemies
local OVERHEAD_H = 5
local OVERHEAD_GAP = 6              -- Pixels above the head
local OVERHEAD_LIGHT = {0.08, 0.3}  -- Light on an enemy where its bars and level start to show, and where they show fully

local LEVEL_EDGE = {{-2, 0}, {2, 0}, {0, -2}, {0, 2}}     -- Where its dark edge is printed

-- Colors
local BG_COLOR = Theme.COLORS.barBack
local EDGE_COLOR = Theme.COLORS.barEdge
local HP_COLOR = {0.85, 0.2, 0.25, 1}
local MANA_COLOR = {0.25, 0.5, 1, 1}
local SHIELD_COLOR = {0.55, 0.85, 1, 1}     -- A tome's mana shield(see Player:updateShield)
local XP_COLOR = {LEVEL_COLOR[1] * 0.85, LEVEL_COLOR[2] * 0.75, LEVEL_COLOR[3], 1}
local TRAIL_COLOR = {1, 1, 1, 0.35}
local TEXT_COLOR = {1, 1, 1, 0.9}
local MARKER_COLOR = {1, 1, 1, 0.9}
local MARKER_BLOCKED_COLOR = {1, 0.3, 0.3, 1}

local TRAIL_SPEED = 3       -- How fast the trail catches up after a loss(fraction per second)

function Hud:new(entity)
    -- Shows the hpBar and manaBar components of an entity, it only reads them
    local hud = {}
    setmetatable(hud, self)
    self.__index = self

    hud.entity = entity
    hud.trails = {}     -- Trail ratio per bar, drains toward the real value after a loss

    return hud
end


local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end


function Hud:drawBar(key, x, y, label, current, max, color, markerValue, w, h)
    -- One bar with a trail behind it, values on top and an optional marker(like a mana cost)
    -- w and h default to the screen bar size, bars without a label show no text(small bars over enemies)
    local BAR_W, BAR_H = w or BAR_W, h or BAR_H
    local ratio = clamp(current / max, 0, 1)

    -- Trail jumps up with gains and drains slowly after losses
    local trail = self.trails[key] or ratio
    if ratio >= trail then
        trail = ratio
    else
        trail = math.max(ratio, trail - TRAIL_SPEED * love.timer.getDelta() * (trail - ratio + 0.05))
    end
    self.trails[key] = trail

    love.graphics.setColor(BG_COLOR)
    love.graphics.rectangle("fill", x, y, BAR_W, BAR_H)
    love.graphics.setColor(TRAIL_COLOR)
    love.graphics.rectangle("fill", x, y, BAR_W * trail, BAR_H)
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", x, y, BAR_W * ratio, BAR_H)
    love.graphics.setColor(EDGE_COLOR)
    love.graphics.setLineWidth(h ~= nil and h < 10 and 1 or 2)     -- Thin around the small bars over enemies
    love.graphics.rectangle("line", x, y, BAR_W, BAR_H)

    -- Marker line, red when the bar is below it
    if markerValue ~= nil and markerValue > 0 then
        local mx = x + BAR_W * clamp(markerValue / max, 0, 1)
        if current < markerValue then
            love.graphics.setColor(MARKER_BLOCKED_COLOR)
        else
            love.graphics.setColor(MARKER_COLOR)
        end
        love.graphics.setLineWidth(2)
        love.graphics.line(mx, y - 2, mx, y + BAR_H + 2)
    end

    if label ~= nil then
        local font = love.graphics.getFont()
        local text = string.format("%s  %d / %d", label, math.floor(current + 0.5), math.floor(max + 0.5))
        love.graphics.setColor(TEXT_COLOR)
        love.graphics.print(text, x + 6, y + (BAR_H - font:getHeight()) / 2)
    end
end


function Hud:drawBoss(boss)
    -- Screen space: a boss's name and a wide health bar across the top of the screen
    local w = love.graphics.getWidth()
    local barW = math.min(560, w - 2 * MARGIN)
    local x, y = math.floor(w / 2 - barW / 2), 48
    love.graphics.push("all")
    local name = boss.displayName or boss.name
    local font = love.graphics.getFont()
    love.graphics.setColor(BOSS_COLOR)
    love.graphics.print(name, math.floor(w / 2 - font:getWidth(name) / 2), y - font:getHeight() - 4)
    self:drawBar("boss", x, y, nil, boss.hpBar.currentHP, boss.hpBar.maxHP, HP_COLOR, nil, barW, BAR_H)
    love.graphics.pop()
end


function Hud:drawOverhead(x, top)
    -- Small bars centered above an entity in world space(inside the camera): hp once it is hurt,
    -- and under it mana for enemies that cast(see magic/enemyCasting)
    -- Drawn after the light so they can be read in a cave, but nothing shows over one that stands in the dark
    local entity = self.entity
    local r, g, b = Lighting.at(entity.body:getWorldCenter())
    local shown = clamp((math.max(r, g, b) - OVERHEAD_LIGHT[1]) / (OVERHEAD_LIGHT[2] - OVERHEAD_LIGHT[1]), 0, 1)
    if shown == 0 then
        return
    end
    local hpBar = entity.hpBar
    local y = top - OVERHEAD_GAP - OVERHEAD_H
    love.graphics.push("all")
    if entity.spells ~= nil and entity.manaBar ~= nil then
        local manaBar = entity.manaBar
        self:drawBar("mana", x - OVERHEAD_W / 2, y, nil, manaBar.currentMana, manaBar.maxMana, MANA_COLOR, nil, OVERHEAD_W, OVERHEAD_H)
        y = y - OVERHEAD_H - 2
    end
    if hpBar ~= nil and hpBar.currentHP < hpBar.maxHP then
        self:drawBar("hp", x - OVERHEAD_W / 2, y, nil, hpBar.currentHP, hpBar.maxHP, HP_COLOR, nil, OVERHEAD_W, OVERHEAD_H)
        y = y - OVERHEAD_H
    end
    -- Its level above the bars, with a dark edge so it shows on a bright sky and on leaves
    -- At the font's own size and on whole pixels, any other smears it
    if entity.level ~= nil then
        local text = "Lv " .. entity.level
        local font = love.graphics.getFont()
        local tx = math.floor(x - font:getWidth(text) / 2)
        local ty = math.floor(y - font:getHeight() - 2)
        love.graphics.setColor(0, 0, 0, 0.75 * shown)
        for i, side in ipairs(LEVEL_EDGE) do
            love.graphics.print(text, tx + side[1], ty + side[2])
        end
        love.graphics.setColor(TEXT_COLOR[1], TEXT_COLOR[2], TEXT_COLOR[3], shown)
        love.graphics.print(text, tx, ty)
    end
    love.graphics.pop()
end


function Hud:drawCooldown(x, y, spell, caster)
    -- Thin strip that refills while the current spell cools down
    local cooldown = spell:getCooldown(caster)
    local ready = 1
    if cooldown > 0 then
        ready = 1 - clamp(spell:cooldownLeft() / cooldown, 0, 1)
    end
    love.graphics.setColor(BG_COLOR)
    love.graphics.rectangle("fill", x, y, BAR_W, COOLDOWN_H)
    love.graphics.setColor(spell:getParams().color)
    love.graphics.rectangle("fill", x, y, BAR_W * ready, COOLDOWN_H)
end


function Hud:drawHotbar()
    -- The first row of the inventory along the bottom of the screen, the selected slot outlined and its item named above
    local entity = self.entity
    if entity.inventory == nil then
        return
    end
    local w, h = love.graphics.getDimensions()
    local size, gap = HOTBAR_CELL, 4
    local x0 = math.floor(w / 2 - (HOTBAR_SIZE * (size + gap) - gap) / 2)
    local y0 = h - size - MARGIN
    local font = love.graphics.getFont()
    for i = 1, HOTBAR_SIZE do
        local x = x0 + (i - 1) * (size + gap)
        local selected = i == entity.hotbarSlot
        Theme.slot(x, y0, size, size, selected and Theme.COLORS.slotSelected or nil)
        local stack = entity.inventory.slots[i]
        if stack then
            love.graphics.setColor(1, 1, 1, 1)
            Items.drawIcon(stack.item, x + 6, y0 + 6, size - 12, stack)
            if stack.count > 1 then
                local tx, ty = x + size - font:getWidth(tostring(stack.count)) - 3, y0 + size - font:getHeight() - 1
                love.graphics.setColor(0, 0, 0, 0.8)
                love.graphics.print(stack.count, tx + 1, ty + 1)
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.print(stack.count, tx, ty)
            end
        end
        -- Key number in the corner
        love.graphics.setColor(Theme.COLORS.label)
        love.graphics.print(i % 10, x + 3, y0 + 2, 0, 0.5, 0.5)
    end
    -- The name isnt shown under an open inventory(it would show through its windows, it names items on hover there)
    local stack = entity.inventory.slots[entity.hotbarSlot]
    if stack and not self.inventoryOpen then
        local name = Items.stackName(stack)
        love.graphics.setColor(TEXT_COLOR)
        love.graphics.print(name, math.floor(w / 2 - font:getWidth(name) / 2), y0 - font:getHeight() - 4)
    end
end


function Hud:drawMeal(x, y)
    -- What it ate and how long that still lasts, beside the bars
    local entity = self.entity
    local meal, left = Meals.of(entity)
    if meal == nil then
        return
    end
    love.graphics.setColor(1, 1, 1, 1)
    Items.drawIcon(entity.meal.item, x, y - 4, 24)
    love.graphics.setColor(TEXT_COLOR)
    love.graphics.print(string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)), x + 28, y)
end


function Hud:drawPotion(x, y)
    -- What it drank and how long that still lasts, then dimmed until it can drink again
    local entity = self.entity
    if entity.potion == nil then
        return
    end
    local potion, left = Potions.of(entity)
    local icon = potion ~= nil and entity.potion.item or entity.potion.last
    if potion == nil then
        left = Potions.wait(entity)
    end
    if left <= 0 or not icon or ITEM_REGISTRY[icon] == nil then
        return
    end
    love.graphics.setColor(1, 1, 1, 1)
    Items.drawIcon(icon, x, y - 4, 24)
    if potion == nil then
        love.graphics.setColor(0, 0, 0, 0.55)
        love.graphics.rectangle("fill", x, y - 4, 24, 24)
    end
    love.graphics.setColor(TEXT_COLOR[1], TEXT_COLOR[2], TEXT_COLOR[3], potion == nil and 0.6 or 1)
    love.graphics.print(string.format("%d:%02d", math.floor(math.ceil(left) / 60), math.ceil(left) % 60), x + 28, y)
end


function Hud:drawWeakness(x, y)
    -- How long its mana still comes back slowly after dying(see world_utils/deathRules): a mana drop with an arrow down
    local left = math.ceil(DeathRules.weakFor(self.entity))
    if left <= 0 then
        return
    end
    love.graphics.setColor(MANA_COLOR)
    love.graphics.circle("fill", x + 9, y + 11, 7)
    love.graphics.polygon("fill", x + 9, y - 4, x + 15, y + 8, x + 3, y + 8)
    love.graphics.setColor(HP_COLOR)
    love.graphics.rectangle("fill", x + 17, y + 2, 4, 8)
    love.graphics.polygon("fill", x + 13, y + 10, x + 25, y + 10, x + 19, y + 17)
    love.graphics.setColor(TEXT_COLOR)
    love.graphics.print(string.format("%d:%02d", math.floor(left / 60), left % 60), x + 28, y)
end


function Hud:draw(spellEntry)
    -- Drawn in screen space after the camera, spellEntry is the spellbook entry the entity casts(optional)
    local entity = self.entity
    if entity == nil then
        return
    end
    local spell = spellEntry and spellEntry.spell
    love.graphics.push("all")
    love.graphics.origin()

    -- Each bar only shows if the entity has that component
    local x, y = MARGIN, MARGIN
    if entity.hpBar ~= nil then
        self:drawBar("hp", x, y, "HP", entity.hpBar.currentHP, entity.hpBar.maxHP, HP_COLOR)
        y = y + BAR_H + GAP
    end

    -- The mana shield, between the HP it guards and the mana that refills it
    if entity.shield ~= nil and entity.shield.max ~= nil then
        self:drawBar("shield", x, y, "Ward", entity.shield.current, entity.shield.max, SHIELD_COLOR)
        y = y + BAR_H + GAP
    end

    if entity.manaBar ~= nil then
        local manaCost = nil
        if spell ~= nil then
            manaCost = spell:getManaCost(entity)
        end
        self:drawBar("mana", x, y, "Mana", entity.manaBar.currentMana, entity.manaBar.maxMana, MANA_COLOR, manaCost)
        y = y + BAR_H + 3
    end

    -- Experience toward the next level
    if entity.xp ~= nil then
        y = y + GAP - 3
        self:drawBar("xp", x, y, "Lv " .. entity.level, entity.xp, Levels.xpToNext(entity.level), XP_COLOR)
        y = y + BAR_H + 3
    end

    self:drawHotbar()

    if spell ~= nil then
        self:drawCooldown(x, y, spell, entity)

        -- Name of the spell and the key it is bound to
        local label = spellEntry.name
        if entity.spellbook ~= nil then
            local key = Spellbooks.keyFor(entity.spellbook, spellEntry.id)
            if key ~= nil then
                label = "[Shift+" .. key .. "] " .. label
            end
        end
        love.graphics.setColor(TEXT_COLOR)
        love.graphics.print(label, x, y + COOLDOWN_H + 4)
    end
    self.bottom = y + COOLDOWN_H + 4 + love.graphics.getFont():getHeight()     -- The bag opens under it(see CharacterScreen)
    self:drawMeal(x + BAR_W + GAP * 2, MARGIN)
    self:drawPotion(x + BAR_W + GAP * 2, MARGIN + 28)
    self:drawWeakness(x + BAR_W + GAP * 2, MARGIN + 56)

    love.graphics.pop()
end

return Hud
