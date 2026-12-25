local MagicCircle = require "magic.magicCircle"
local Spell = require "magic.spell"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- A spell shown on a page(see ui/sheet): its magic circle, its runes, and what it does when a caster casts it
-- Used wherever a block holds or takes a spell(a Binding Stone, a Spell Turret, the Scribe's Desk)
local SpellView = {}


function SpellView.rows(spell, caster, harmless)
    -- What it does cast by this caster, with its stats and gear: a list of {name, value, bad}
    -- harmless leaves its damage out
    local form = RUNE_REGISTRY[spell.core]
    local params = setmetatable({damage = spell:getDamage(caster)}, {__index = spell:getParams()})
    Spell.applyMods(params, spell.core, caster)
    local most = spell:getMaxComplexity(caster)
    local rows = {
        {"Complexity", string.format("%d / %d", params.complexity, most), params.complexity > most},
        {"Mana", tostring(spell:getManaCost(caster))},
        {"Cooldown", string.format("%.2fs", spell:getCooldown(caster))},
    }
    if not harmless and not (form.hiddenStats or {}).damage then
        table.insert(rows, {"Damage", string.format("%.1f", params.damage)})
    end
    for i, stat in ipairs(form.stats or {}) do
        local value = params[stat[2]]
        if value ~= nil and value ~= 0 then
            table.insert(rows, {stat[1], type(stat[3]) == "function" and stat[3](value) or string.format(stat[3], value)})
        end
    end
    return rows
end


function SpellView.circle(spell, x, y, w, h)
    -- Its magic circle on a dark page, as big as fits with the circles it triggers. Only the page for no spell
    love.graphics.setColor(Theme.COLORS.stage)
    love.graphics.rectangle("fill", x, y, w, h)
    if not spell then
        return
    end
    local left, top, right, bottom = 0, 0, 0, 0
    MagicCircle.layout(spell, 0, 0, 1, 1, {ring = function(cx, cy, radius, scale)
        local far = radius + MagicCircle.SLOT_RADIUS * scale
        left, top = math.min(left, cx - far), math.min(top, cy - far)
        right, bottom = math.max(right, cx + far), math.max(bottom, cy + far)
    end})
    local scale = math.min((w - 28) / (right - left), (h - 28) / (bottom - top))      -- Its ticks go past the ring
    MagicCircle.draw(spell, x + w / 2 - (left + right) / 2 * scale, y + h / 2 - (top + bottom) / 2 * scale, scale)
end


function SpellView.runes(sheet, spell, left, y, w)
    -- Its runes in their colors, how many of each, returns the y under them
    local names, counts = {spell.core}, {[spell.core] = 1}
    for i, slot in ipairs(spell.slots) do
        local name = spell:readSlot(slot)
        if name then
            if counts[name] == nil then
                table.insert(names, name)
            end
            counts[name] = (counts[name] or 0) + 1
        end
    end
    local x = 0
    for i, name in ipairs(names) do
        local text = name .. (counts[name] > 1 and " x" .. counts[name] or "")
        local tw = sheet.font:getWidth(text)
        if x > 0 and x + tw > w then
            x, y = 0, y + Sheet.LINE
        end
        sheet:text(text, left + x, y, RUNE_REGISTRY[name] and RUNE_REGISTRY[name].color)
        x = x + tw + 14
    end
    return y + Sheet.LINE
end


function SpellView.stats(sheet, rows, x, y, w, bottom)
    -- The rows that fit above bottom, returns the y under them
    for i, row in ipairs(rows) do
        if y + Sheet.LINE <= bottom then
            y = sheet:row(row[1], row[2], x, y, w, row[3] and Theme.COLORS.bad or nil)
        end
    end
    return y
end

return SpellView
