local Slab = require "libraries.Slab"
local Inventories = require "items.inventories"
local SlotWidget = require "ui.slotWidget"
local Scrolls = require "items.scrolls"
local Sheet = require "ui.sheet"
local SpellView = require "ui.spellView"
local Theme = require "ui.theme"

-- The Scribe's Desk screen, shown in the middle while a desk is open(see CharacterScreen)
-- Blank Scrolls go in its slot. The player's spells are listed, the picked one is shown and Bind turns a blank into a
-- Bound Scroll holding a copy of it, put in the inventory(or dropped at the desk when it is full)
local ScribePanel = {}

local W, H = 760, 520
local LIST_W = 330
local ROW_H = 28
local STAGE_H = 200         -- The picked spell's circle

local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad


function ScribePanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.hint = nil
    panel.sheet = Sheet:new("ScribePage")
    panel.picked = nil      -- The id of the spell to bind, the first one until another is clicked
    panel.scroll = 0        -- Of the spells, in rows
    return panel
end


local function acceptsBlank(stack)
    -- Anything a spell can be bound to(item.bindsInto, see items/scrolls)
    local item = ITEM_REGISTRY[stack.item]
    if item == nil or item.bindsInto == nil then
        return false, "Only Blank Scrolls go here"
    end
    return true
end


function ScribePanel:shiftIn(desk, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick), returns how many went in
    local moved
    desk.slot, moved = SlotWidget.fill(desk.slot, stack, acceptsBlank)
    return moved
end


function ScribePanel:bind(desk, entry)
    -- One blank from the slot becomes what it binds into(a Blank Scroll a Bound Scroll), holding the spell
    local stack = Scrolls.bind(entry.name, entry.spell, ITEM_REGISTRY[desk.slot.item].bindsInto)
    desk.slot.count = desk.slot.count - 1
    if desk.slot.count <= 0 then
        desk.slot = false
    end
    if Inventories.addStack(self.screen.owner.inventory, stack) > 0 then
        map.drops:spawn(stack.item, 1, desk.x + desk.width / 2, desk.y, true, nil, stack.data)
    end
    self.hint = {text = "Bound " .. entry.name, color = GOOD_COLOR}
end


function ScribePanel:size()
    return W, H
end


function ScribePanel:hoveredStack()
    return self.hovered
end


function ScribePanel:wheel(dy)
    self.scroll = self.scroll - dy
    return true
end


function ScribePanel:drawSpells(h)
    -- The player's spells, returns the picked one
    local sheet = self.sheet
    local spells = self.screen.owner.spellbook.spells
    local top = sheet:heading("Your spells", 0, 0, LIST_W)
    local rows = math.floor((h - top) / ROW_H)
    self.scroll = math.max(0, math.min(self.scroll, #spells - rows))
    local picked = spells[1]
    for i, entry in ipairs(spells) do
        if entry.id == self.picked then
            picked = entry
        end
    end
    for i = 1, math.min(rows, #spells) do
        local entry = spells[self.scroll + i]
        local y = top + (i - 1) * ROW_H
        if sheet:button(sheet:fit(entry.name, LIST_W - 100), 0, y, LIST_W, ROW_H - 3, {selected = entry == picked, align = "left"}) then
            self.picked, self.hint, picked = entry.id, nil, entry
        end
        sheet:text(entry.spell.core, 0, y + 2, RUNE_REGISTRY[entry.spell.core].color, "right", LIST_W - 10, true)
    end
    return picked
end


function ScribePanel:update(x, y, windowW, windowH, desk)
    Slab.BeginWindow("ScribesDesk", {
        Title = "Scribe's Desk", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        self.hovered = nil
        sheet:begin(w, h)
        local entry = self:drawSpells(h)

        local left = LIST_W + 26
        w = w - left
        local top = sheet:heading(entry and sheet:fit(entry.name, w) or "No spell", left, 0, w)
        SpellView.circle(entry and entry.spell, left, top, w, STAGE_H)
        top = top + STAGE_H + 8
        if entry ~= nil then
            top = SpellView.runes(sheet, entry.spell, left, top, w)
            local params = entry.spell:getParams()
            top = sheet:row("Complexity", params.complexity, left, top, w)
            top = sheet:row("Mana", string.format("%.1f", params.manaCost), left, top, w)
        end

        -- The blanks and the button, always at the same place
        local slotY = h - 122
        local before = desk.slot
        local reason, over
        desk.slot, reason, over = SlotWidget.update(sheet, desk.slot, left, slotY, self.screen, acceptsBlank, "Blank")
        if over then
            self.hovered = desk.slot or nil
        end
        if reason ~= nil then
            self.hint = {text = reason, color = BAD_COLOR}
        elseif desk.slot ~= before then
            self.hint = nil
        end
        if sheet:button("Bind into a scroll", left + 58, slotY + 7, w - 58, 32, {disabled = not desk.slot or entry == nil}) then
            self:bind(desk, entry)
        end
        local text, color = "It keeps the spell as it is now, editing the spell later doesnt change it", HINT_COLOR
        if self.hint ~= nil then
            text, color = self.hint.text, self.hint.color
        elseif not desk.slot then
            text = "Put Blank Scrolls in the slot"
        end
        sheet:wrapped(text, left, slotY + 54, w, color)
        sheet:finish()
    Slab.EndWindow()
end

return ScribePanel
