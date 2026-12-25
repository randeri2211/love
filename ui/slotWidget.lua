local Slab = require "libraries.Slab"
local Items = require "items.items"
local Inventories = require "items.inventories"
local Theme = require "ui.theme"

-- One item slot on a page(see ui/sheet), worked with the stack held in the character screen's hand(see CharacterScreen):
-- a click with nothing held takes the slot's stack, with a held stack the slot takes it if accepts says so(merging
-- the same item, swapping another). Used by blocks with a few slots(a Forge, a Spell Turret, a helper's gear)
local SlotWidget = {}

local CELL = 46
SlotWidget.CELL = CELL
local ICON = 32
local HOVER_EDGE = Theme.COLORS.slotHover
local LABEL_COLOR = Theme.COLORS.label


function SlotWidget.fill(slot, stack, accepts)
    -- Puts what it can of stack into a slot(shift+click from the inventory, see CharacterScreen:shiftClick): an empty
    -- slot takes the stack, one of the same item tops up. Returns the slot and how many went in
    if stack.count <= 0 or not accepts(stack) then
        return slot, 0
    end
    if not slot then
        return Items.copy(stack), stack.count
    end
    if slot.item == stack.item and slot.data == nil and stack.data == nil then
        local moved = math.min(stack.count, Items.maxStack(slot.item) - slot.count)
        slot.count = slot.count + moved
        return slot, moved
    end
    return slot, 0
end


function SlotWidget.paint(stack, x, y, hovered, label)
    -- The slot at x, y of what is being drawn into(a canvas, a page, see ui/sheet)
    love.graphics.push("all")
    love.graphics.translate(x, y)
    Theme.slot(2, 2, CELL - 4, CELL - 4, hovered and HOVER_EDGE or nil)
    if stack then
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(stack.item, (CELL - ICON) / 2, (CELL - ICON) / 2, ICON, stack)
        if stack.count > 1 then
            local font = love.graphics.getFont()
            local tx, ty = CELL - font:getWidth(tostring(stack.count)) - 4, CELL - font:getHeight() - 2
            love.graphics.setColor(0, 0, 0, 0.8)
            love.graphics.print(tostring(stack.count), tx + 1, ty + 1)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.print(tostring(stack.count), tx, ty)
        end
    elseif label ~= nil then
        local font = love.graphics.getFont()
        love.graphics.setColor(LABEL_COLOR)
        love.graphics.print(label, (CELL - font:getWidth(label) * 0.5) / 2, (CELL - font:getHeight() * 0.5) / 2, 0, 0.5, 0.5)
    end
    love.graphics.pop()
end


function SlotWidget.update(sheet, stack, x, y, screen, accepts, label)
    -- Draws the slot at x, y of the page and handles a click on it, returns the slot's stack after the click(false when
    -- empty), the reason the held stack didnt go in(nil when it did, or nothing was tried), and if the mouse is over it
    local over = sheet:over(x, y, CELL, CELL)
    local reason = nil
    if over and Slab.IsMouseClicked(1) then
        stack, reason = SlotWidget.click(stack, screen, accepts)
    end
    SlotWidget.paint(stack, x, y, over, label)
    return stack, reason, over
end


function SlotWidget.click(stack, screen, accepts)
    -- What a click on a slot with that stack does, returns the stack in it after and the reason nothing went in
    local held = screen.held
    if held == nil and stack and love.keyboard.isDown("lshift", "rshift") then
        -- Shift+click sends the stack to the inventory, what doesnt fit stays
        local left = Inventories.addStack(screen.owner.inventory, stack)
        if left > 0 then
            stack.count = left
            return stack, "No room in the inventory"
        end
        return false, nil
    end
    if held == nil then
        screen.held = stack or nil
        return false, nil
    end
    local ok, reason = accepts(held)
    if not ok then
        return stack, reason
    end
    if stack and stack.item == held.item and held.data == nil and stack.data == nil then
        -- The same item tops the slot up, what doesnt fit stays in the hand
        local room = Items.maxStack(stack.item) - stack.count
        local moved = math.min(room, held.count)
        stack.count = stack.count + moved
        held.count = held.count - moved
        screen.held = held.count > 0 and held or nil
        return stack, nil
    end
    screen.held = stack or nil
    return held, nil
end

return SlotWidget
