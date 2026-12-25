local Slab = require "libraries.Slab"
local utf8 = require "utf8"
local Items = require "items.items"
local Inventories = require "items.inventories"
local Theme = require "ui.theme"

-- The open chest, in the place of the character next to the inventory(see CharacterScreen)
-- Its slots work like the inventory ones(the screen does the clicks and the drawing), Shift+click sends a stack across
-- Rename opens a box to type its name in: Enter or Save keeps it, Escape or Cancel doesnt, an empty one gives its own back
-- Store all and Store matching leave the hotbar and locked slots where they are
local ChestPanel = {}

local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
ChestPanel.EXTRA_H = 154        -- Window height over the grid: title, the name, the buttons and the hint lines


function ChestPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self
    panel.screen = screen
    panel.message = nil         -- What the last button did
    panel.renaming = nil        -- The chest whose name is being typed, and the text so far
    panel.text = ""
    return panel
end


function ChestPanel:size(block, grid)
    -- As wide as its grid, a row of slots for every row of the chest
    return grid.w + 20, math.ceil(block.inventory.size / grid.columns) * grid.cell
end


function ChestPanel:typing(block)
    -- True while its text box has the keyboard(see UIHandler:update)
    return self.renaming ~= nil and self.renaming == block
end


function ChestPanel:stopTyping()
    self.renaming = nil
    Slab.SetInputFocus(nil)
end


function ChestPanel:nameRow(chest, w)
    if self.renaming ~= chest then
        self.renaming = nil     -- Another chest was opened meanwhile
        if Slab.Button("Rename", {W = w}) then
            self.renaming, self.text = chest, chest.customName or ""
            self.opening = true
        end
        return
    end
    if self.opening then
        Slab.SetInputFocus("ChestName")
        self.opening, self.toEnd = false, true
    elseif self.toEnd then
        Slab.SetInputCursorPos(utf8.len(self.text) or 0)     -- Behind the name it has
        self.toEnd = false
    end
    if Slab.Input("ChestName", {Text = self.text, ReturnOnText = true, W = w - 150}) then
        self.text = Slab.GetInputText()
    end
    Slab.SameLine()
    local save = Slab.Button("Save", {W = 60})
    Slab.SameLine()
    local cancel = Slab.Button("Cancel", {W = 70})
    if save or Slab.IsKeyPressed("return") or Slab.IsKeyPressed("kpenter") then
        chest:rename(self.text)
        self:stopTyping()
    elseif cancel then
        self:stopTyping()
    end
end


function ChestPanel:hoveredStack(block)
    return self.hovered and block.inventory.slots[self.hovered] or nil
end


function ChestPanel:update(x, y, w, gridH, block)
    -- gridH is the height of its grid(see size), the window is taller by EXTRA_H
    local screen = self.screen
    local gridW = w - 20
    local chest, inventory = block.inventory, screen.owner.inventory
    Slab.BeginWindow("ChestWindow", {
        Title = block:title(), X = x, Y = y, W = w, H = gridH + ChestPanel.EXTRA_H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        self:nameRow(block, w - 20)
        local buttonW = math.floor((w - 40) / 3)
        if Slab.Button("Store all", {W = buttonW}) then
            self:report(Inventories.storeAll(inventory, chest, false, screen:storeSkip()), "Stored")
        end
        Slab.SameLine()
        if Slab.Button("Store matching", {W = buttonW}) then
            self:report(Inventories.storeAll(inventory, chest, true, screen:storeSkip()), "Stored")
        end
        Slab.SameLine()
        if Slab.Button("Take all", {W = buttonW}) then
            self:report(Inventories.storeAll(chest, inventory, false), "Took")
        end

        local ox, oy = Slab.GetCursorPos({Absolute = true})
        self.hovered = screen:handleSlots(chest, ox, oy, gridW, gridH)
        Slab.Image("ChestGrid", {Image = screen:drawSlots("chestCanvas", chest, gridW, gridH, self.hovered)})

        local slot = self.hovered and chest.slots[self.hovered]
        if slot then
            Slab.Text(string.format("%s  x%d", Items.stackName(slot), slot.count))
        elseif self.message ~= nil then
            Slab.Text(self.message, {Color = GOOD_COLOR})
        else
            Slab.Text("Shift+click: move a stack across", {Color = HINT_COLOR})
        end
        Slab.Text("The hotbar and locked slots stay put", {Color = HINT_COLOR})
    Slab.EndWindow()
end


function ChestPanel:report(moved, verb)
    self.message = moved > 0 and string.format("%s %d stack%s", verb, moved, moved > 1 and "s" or "") or "Nothing to move"
end

return ChestPanel
