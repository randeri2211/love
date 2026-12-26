local Slab = require "libraries.Slab"
local Items = require "items.items"
local Inventories = require "items.inventories"
local Potions = require "items.potions"
local SlotWidget = require "ui.slotWidget"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- A cauldron's screen(see blocks/cauldron), shown in the middle while it is open(see CharacterScreen): what goes in, what it
-- makes and what a spell does to it, the bottles that came out, and every potion with what it takes. A click on one puts
-- that in from the inventory
local CauldronPanel = {}

local W, H = 760, 450
local LEFT_W = 300
local LIST_X = 336
local ROW_H = 58
local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad
local GOLD = Theme.COLORS.gold


function CauldronPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.sheet = Sheet:new("CauldronPage")
    panel.hint = nil        -- Why the last thing tried didnt work
    panel.hovered = nil     -- The stack under the mouse, for its tooltip
    panel.scroll = 0        -- Of the potions, in rows
    return panel
end


function CauldronPanel:size()
    return W, H
end


function CauldronPanel:hoveredStack()
    return self.hovered
end


function CauldronPanel:wheel(dy)
    self.scroll = self.scroll - dy
    return true
end


local function accepts(stack)
    for i, kind in ipairs(Potions.LIST) do
        for j, input in ipairs(kind.inputs) do
            if input.item == stack.item then
                return true
            end
        end
    end
    return false, "No potion takes " .. Items.displayName(stack.item)
end


function CauldronPanel:shiftIn(cauldron, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick): with its own kind first, then in an empty slot
    for pass = 1, 2 do
        for i, slot in ipairs(cauldron.inputs) do
            if pass == 1 and slot and slot.item == stack.item or pass == 2 and not slot then
                local moved
                cauldron.inputs[i], moved = SlotWidget.fill(slot, stack, accepts)
                if moved > 0 then
                    return moved
                end
            end
        end
    end
    return 0
end


function CauldronPanel:slot(stack, x, y, takes, label)
    local after, reason, over = SlotWidget.update(self.sheet, stack, x, y, self.screen, takes, label)
    if after ~= stack then
        self.hint = nil
    end
    self.hint = reason or self.hint
    if over then
        self.hovered = after or nil
    end
    return after
end


function CauldronPanel:putIn(cauldron, kind)
    -- What one brew of a potion takes, from the inventory. What it has no use for goes back there
    local bag = self.screen.owner.inventory
    local wanted = {}
    for i, input in ipairs(kind.inputs) do
        wanted[input.item] = input.count
        local have = Inventories.count(bag, input.item)
        if have < input.count then
            self.hint = string.format("You need %d more %s", input.count - have, Items.displayName(input.item))
            return false
        end
    end
    for i, stack in ipairs(cauldron.inputs) do
        if stack and wanted[stack.item] == nil then
            stack.count = Inventories.addStack(bag, stack)
            cauldron.inputs[i] = stack.count > 0 and stack or false
            if stack.count > 0 then
                self.hint = "No room in the inventory"
                return false
            end
        end
    end
    for i, input in ipairs(kind.inputs) do
        local moved = self:shiftIn(cauldron, {item = input.item, count = input.count})
        Inventories.remove(bag, input.item, moved)
    end
    self.hint = nil
    return true
end


function CauldronPanel:drawBrew(cauldron)
    local sheet = self.sheet
    local y = sheet:heading("Brew", 0, 0, LEFT_W)
    for i = 1, #cauldron.inputs do
        cauldron.inputs[i] = self:slot(cauldron.inputs[i], (i - 1) * (SlotWidget.CELL + 4), y, accepts, i == 1 and "In" or nil)
    end
    sheet:text(">", LEFT_W - SlotWidget.CELL - 26, y + 14, HINT_COLOR)
    cauldron.output = self:slot(cauldron.output, LEFT_W - SlotWidget.CELL, y, function()
        return false, "Take from here, nothing goes in"
    end, "Out")
    y = y + SlotWidget.CELL + 8
    local kind = cauldron:brew()
    if kind ~= nil then
        y = sheet:wrapped(kind.title .. ": now cast a spell at the cauldron", 0, y, LEFT_W, GOOD_COLOR)
    else
        y = sheet:wrapped(cauldron:problem() == "It is empty" and "Pick a potion, or put in what it is made from" or "These dont make a potion yet",
            0, y, LEFT_W, HINT_COLOR)
    end
    y = sheet:heading("The spell decides", 0, y + 12, LEFT_W)
    local more = string.format("%d%%", math.floor((BREW_RUNE_POWER - 1) * 100 + 0.5))
    y = sheet:row("Each Damage", more .. " stronger", 0, y, LEFT_W)
    y = sheet:row("Each Decelerate", more .. " longer", 0, y, LEFT_W)
    y = sheet:row("Each Size", "1 more bottle", 0, y, LEFT_W)
    y = sheet:row("Any other spell", BREW_BOTTLES .. " plain bottles", 0, y, LEFT_W)
    local level = self.screen.owner.level
    local slots, at = Potions.slots(level), Potions.nextSlot(level)
    y = sheet:row("Your runes that count", slots, 0, y + 6, LEFT_W, GOLD)
    if at ~= nil then
        y = sheet:row("One more at level", at, 0, y, LEFT_W, HINT_COLOR)
    end
    if self.hint ~= nil then
        sheet:wrapped(self.hint, 0, y + 10, LEFT_W, BAD_COLOR)
    end
end


function CauldronPanel:drawPotions(cauldron, x, w, h)
    local sheet = self.sheet
    local bag = self.screen.owner.inventory
    local top = sheet:heading("Potions, click one to put in what it takes", x, 0, w)
    local rows = math.floor((h - top) / ROW_H)
    self.scroll = math.max(0, math.min(self.scroll, #Potions.LIST - rows))
    local current = cauldron:brew()
    for i = 1, math.min(rows, #Potions.LIST) do
        local kind = Potions.LIST[self.scroll + i]
        local y = top + (i - 1) * ROW_H
        local over = sheet:over(x, y, w, ROW_H - 4)
        Theme.slot(x, y, w, ROW_H - 4, over and GOLD or nil)
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(kind.name, x + 8, y + 11, 32)
        sheet:text(kind.title, x + 50, y + 6, current == kind and GOOD_COLOR or GOLD)
        local ix = x + 50
        for j, input in ipairs(kind.inputs) do
            love.graphics.setColor(1, 1, 1, 1)
            Items.drawIcon(input.item, ix, y + 26, 22)
            local have = Inventories.count(bag, input.item)
            local text = have .. "/" .. input.count
            sheet:text(text, ix + 26, y + 28, have >= input.count and GOOD_COLOR or HINT_COLOR)
            if sheet:over(ix, y + 24, 26, 26) then
                self.hovered = {item = input.item, count = input.count}
            end
            ix = ix + 40 + sheet.font:getWidth(text)
        end
        if sheet:over(x, y, 46, ROW_H - 4) then
            self.hovered = {item = kind.name, count = 1}
        end
        if over and Slab.IsMouseClicked(1) and self.screen.held == nil then
            self:putIn(cauldron, kind)
        end
    end
    sheet:scrollbar(self.scroll * ROW_H, #Potions.LIST * ROW_H, x + w + 4, top, rows * ROW_H)
end


function CauldronPanel:update(x, y, windowW, windowH, cauldron)
    Slab.BeginWindow("Cauldron", {
        Title = Items.displayName(cauldron.name), X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local w, h = Sheet.inner(windowW, windowH)
        self.hovered = nil
        self.sheet:begin(w, h)
        self:drawBrew(cauldron)
        self:drawPotions(cauldron, LIST_X, w - LIST_X - 10, h)
        self.sheet:finish()
    Slab.EndWindow()
end

return CauldronPanel
