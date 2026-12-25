local Slab = require "libraries.Slab"
local Items = require "items.items"
local SlotWidget = require "ui.slotWidget"
local Processing = require "items.processing"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- A processing station's screen(the Forge), shown in the middle while it is open(see CharacterScreen)
-- Its input, fuel and output slots with how far along the current item is and what powers it, and what it can make
local ProcessPanel = {}

local W, H = 760, 430
local LEFT_W = 290
local LIST_X = 326
local ROW_H = 40            -- Of what it makes
local BAR_X, BAR_W, BAR_H = 58, 170, 14
local BAR_FILL = {1, 0.65, 0.3, 1}
local BAR_POWERED = {0.45, 0.85, 1, 1}
local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad


function ProcessPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.sheet = Sheet:new("ProcessPage")
    panel.hint = nil
    panel.hovered = nil     -- The stack under the mouse, for its tooltip
    panel.scroll = 0        -- Of what it makes, in rows
    return panel
end


function ProcessPanel:size()
    return W, H
end


function ProcessPanel:hoveredStack()
    return self.hovered
end


function ProcessPanel:wheel(dy)
    self.scroll = self.scroll - dy
    return true
end


local function acceptsInput(station)
    return function(stack)
        if Processing.forInput(station.name, stack.item) == nil then
            return false, "It does nothing with " .. Items.displayName(stack.item)
        end
        return true
    end
end


local function acceptsFuel(stack)
    if Processing.fuel(stack.item) == nil then
        return false, Items.displayName(stack.item) .. " doesnt burn"
    end
    return true
end


function ProcessPanel:shiftIn(station, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick): what it processes to the input, what burns to
    -- the fuel. Returns how many went in
    local moved
    station.input, moved = SlotWidget.fill(station.input, stack, acceptsInput(station))
    if moved == 0 and not station.info.manaOnly then
        station.fuel, moved = SlotWidget.fill(station.fuel, stack, acceptsFuel)
    end
    return moved
end


function ProcessPanel:slot(stack, x, y, accepts, label)
    local after, reason, over = SlotWidget.update(self.sheet, stack, x, y, self.screen, accepts, label)
    if after ~= stack then
        self.hint = nil
    end
    self.hint = reason or self.hint
    if over then
        self.hovered = after or nil
    end
    return after
end


function ProcessPanel:drawWork(station, h)
    -- In, how far along, out, and the fuel under them
    local sheet = self.sheet
    local y = sheet:heading("Work", 0, 0, LEFT_W)
    local process = station.input and Processing.forInput(station.name, station.input.item)
    station.input = self:slot(station.input, 0, y, acceptsInput(station), "In")
    sheet:bar(process and station.progress / process.time or 0, BAR_X, y + (SlotWidget.CELL - BAR_H) / 2, BAR_W, BAR_H,
        station.powered and BAR_POWERED or BAR_FILL)
    station.output = self:slot(station.output, LEFT_W - SlotWidget.CELL, y, function()
        return false, "Take from here, nothing goes in"
    end, "Out")
    y = y + SlotWidget.CELL + 8
    y = sheet:wrapped(station.state, 0, y, LEFT_W, station.state:match("^Working") and GOOD_COLOR or HINT_COLOR)

    y = sheet:heading("Power", 0, y + 10, LEFT_W)
    if not station.info.manaOnly then       -- A station that only works on mana has nothing to burn
        station.fuel = self:slot(station.fuel, 0, y, acceptsFuel, "Fuel")
        sheet:text(station.burn > 0 and string.format("Burning: %d s left", math.ceil(station.burn)) or "Burns wood and other fuel",
            BAR_X, y + 12, station.burn > 0 and Theme.COLORS.gold or HINT_COLOR)
        y = y + SlotWidget.CELL + 8
    end
    if station.powered then
        local rate = Processing.manaRate(process)
        y = sheet:wrapped(string.format("Mana: %g a second, %dx faster", math.floor(rate * 10 + 0.5) / 10, STATION_POWERED_SPEED), 0, y, LEFT_W, Theme.COLORS.magic)
        y = sheet:wrapped("Takes from and fills chests next to it", 0, y, LEFT_W, HINT_COLOR)
    else
        y = sheet:wrapped("A mana network makes it faster and lets it use the chests next to it", 0, y, LEFT_W, HINT_COLOR)
    end
    if self.hint ~= nil then
        sheet:wrapped(self.hint, 0, y + 8, LEFT_W, BAD_COLOR)
    end
end


function ProcessPanel:drawMakes(station, x, w, h)
    -- What it can make: from what, into what, and how long it takes
    local sheet = self.sheet
    local top = sheet:heading("It makes", x, 0, w)
    local processes = Processing.ofStation(station.name)
    local rows = math.floor((h - top) / ROW_H)
    self.scroll = math.max(0, math.min(self.scroll, #processes - rows))
    for i = 1, math.min(rows, #processes) do
        local process = processes[self.scroll + i]
        local y = top + (i - 1) * ROW_H
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(process.input.item, x, y, 32)
        sheet:text((process.input.count > 1 and "x" .. process.input.count or "") .. " >", x + 36, y + 6, HINT_COLOR)
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(process.output.item, x + 78, y, 32)
        -- A process that needs mana always runs powered, so it shows the time it really takes
        local seconds = process.needsMana and process.time / STATION_POWERED_SPEED or process.time
        local cost = string.format("%g s", seconds) .. (process.mana and string.format(", %d mana", process.mana) or (process.needsMana and ", mana" or ""))
        sheet:text(cost, x, y + 6, HINT_COLOR, "right", w)
        local count = process.output.count or 1
        sheet:text(sheet:fit(Items.displayName(process.output.item) .. (count > 1 and " x" .. count or ""),
            w - 118 - sheet.font:getWidth(cost) - 10), x + 118, y + 6)
        if sheet:over(x, y, 34, ROW_H) then
            self.hovered = {item = process.input.item, count = process.input.count}
        elseif sheet:over(x + 34, y, w - 34, ROW_H) then
            self.hovered = {item = process.output.item, count = count}
        end
    end
    if #processes > rows then
        sheet:text(string.format("%d-%d of %d", self.scroll + 1, self.scroll + rows, #processes), x, 0, HINT_COLOR, "right", w)
    end
end


function ProcessPanel:update(x, y, windowW, windowH, station)
    Slab.BeginWindow("ProcessStation", {
        Title = station.info.displayName or station.info.name, X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local w, h = Sheet.inner(windowW, windowH)
        self.hovered = nil
        self.sheet:begin(w, h)
        self:drawWork(station, h)
        self:drawMakes(station, LIST_X, w - LIST_X, h)
        self.sheet:finish()
    Slab.EndWindow()
end

return ProcessPanel
