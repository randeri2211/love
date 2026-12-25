local Items = require "items.items"
local Players = require "entities.players"
local Tools = require "items.tools"
local Theme = require "ui.theme"
local Sets = require "items.sets"

-- The box next to the mouse that says what an item is and does, drawn over every window(see UIHandler:drawTop)
-- Parts and tools describe themselves(Tools.describe), armor shows its defense, stats and set,
-- trinkets and focuses what their effect does, other items only their name
local ItemTooltip = {}

local PAD = 8
local OFFSET = 18       -- Pixels from the mouse
local NAME_COLOR = Theme.COLORS.gold
local INFO_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad


function ItemTooltip.lines(stack)
    -- {text, good} lines under the name of the stack
    local item = ITEM_REGISTRY[stack.item]
    local lines = Tools.describe(stack)
    if lines == nil and item ~= nil and item.armor ~= nil then
        lines = {{text = string.format("Defense  %d", item.armor.defense), good = true}}
        for stat, amount in pairs(item.armor.stats or {}) do
            table.insert(lines, {text = string.format("%+d %s", amount, stat), good = amount > 0})
        end
        for element, amount in pairs(item.armor.resist or {}) do
            table.insert(lines, {text = string.format("%+d %s resistance", amount, element), good = amount > 0})
        end
        -- Its set: every tier, lit when the player wears enough pieces of it
        local set = item.armor.set and ARMOR_SET_REGISTRY[item.armor.set]
        if set ~= nil then
            local worn = Players.localPlayer ~= nil and Players.localPlayer.equipment and Sets.worn(Players.localPlayer.equipment)[item.armor.set] or 0
            table.insert(lines, {text = string.format("%s set (%d/%d)", set.title, worn, #ARMOR_SLOTS)})
            for need = 1, #ARMOR_SLOTS do
                local tier = set.tiers[need]
                if tier ~= nil then
                    for j, text in ipairs(tier.text) do
                        table.insert(lines, {text = string.format("  %d: %s", need, text), good = worn >= need or nil})
                    end
                end
            end
        end
    end
    if lines == nil and item ~= nil and item.effect ~= nil then
        -- Off hand items say what they are(Focus, Tome, Shield) and where they go
        lines = {{text = item.trinket and "Trinket" or ((item.offHand or "Focus") .. ", off hand")}}
        for i, text in ipairs(item.effect.text or {}) do
            table.insert(lines, {text = text, good = true})
        end
    end
    -- Items that describe their own stack(a Bound Scroll shows the spell in it, see items/scrolls)
    if lines == nil and item ~= nil and item.tooltipLines ~= nil then
        lines = item.tooltipLines(stack)
    end
    return lines or {}
end


function ItemTooltip.draw(stack, mx, my)
    -- Screen space, beside the mouse and kept on the screen
    local font = love.graphics.getFont()
    local rows = {{text = Items.stackName(stack), color = NAME_COLOR}}
    for i, line in ipairs(ItemTooltip.lines(stack)) do
        local color = line.good == true and GOOD_COLOR or (line.good == false and BAD_COLOR or INFO_COLOR)
        table.insert(rows, {text = line.text, color = color})
    end
    local w, lineH = 0, font:getHeight()
    for i, row in ipairs(rows) do
        w = math.max(w, font:getWidth(row.text))
    end
    local h = #rows * lineH + PAD * 2
    w = w + PAD * 2
    local sw, sh = love.graphics.getDimensions()
    local x = math.min(mx + OFFSET, sw - w - 4)
    local y = math.min(my + OFFSET, sh - h - 4)

    love.graphics.push("all")
    love.graphics.origin()
    Theme.panel(x, y, w, h)
    for i, row in ipairs(rows) do
        love.graphics.setColor(row.color)
        love.graphics.print(row.text, x + PAD, y + PAD + (i - 1) * lineH)
    end
    love.graphics.pop()
end

return ItemTooltip
