local Slab = require "libraries.Slab"
local Items = require "items.items"
local Tools = require "items.tools"
local ArcaneTables = require "items.arcaneTables"
local Inventories = require "items.inventories"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- The arcane table screen, shown in the middle while a table is open(see CharacterScreen)
-- The input slots are laid out in the shape of the tool, the output slot shows what they make, what it does is next to them
-- Clicks use the hand of the character screen, so parts move between the inventory and the table like any stack
local ArcanePanel = {}

-- Layout
local CELL = 46
local ICON = 32
local W, H = 760, 430
local BENCH_W, BENCH_Y = 310, 44         -- Where the slots are on the page
local BENCH_H = 280
-- Each tool kind's slots and outline on the bench come with the kind(Tools.KINDS bench)
local OUTPUT_SPOT = {236, 160}
local LABELS = {rod = "Rod", largeRod = "Large rod", core = "Core", mote = "Mote"}

-- Colors
local SLOT_EDGE = Theme.COLORS.slotDark
local HOVER_EDGE = Theme.COLORS.slotHover
local OUTPUT_EDGE = Theme.COLORS.gold
local SHAPE_COLOR = {0.45, 0.35, 0.75, 0.35}
local LABEL_COLOR = Theme.COLORS.label
local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad


function ArcanePanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen   -- The character screen, its held stack is the hand
    panel.hovered = nil     -- Input index or "output" under the mouse
    panel.hint = nil
    panel.sheet = Sheet:new("ArcanePage")
    return panel
end


local function spots(station)
    return Tools.KINDS[station.kind].bench.spots
end


local kindOrder = nil        -- Every tool kind in their order at the table, made the first time it is asked

local function kindsInOrder()
    -- Every tool kind, in their order at the table
    if kindOrder == nil then
        kindOrder = {}
        for kind, def in pairs(Tools.KINDS) do
            table.insert(kindOrder, kind)
        end
        table.sort(kindOrder, function(a, b) return Tools.KINDS[a].order < Tools.KINDS[b].order end)
    end
    return kindOrder
end


function ArcanePanel:shown(station)
    -- The tool the parts make and what it would do in the main hand(its effect lines), for showing only: made again
    -- only when the parts or the kind change, not every frame. The tool taken out is always a new one(see shiftOut)
    local same = self.shownKind == station.kind and self.shownParts ~= nil
    local layout = Tools.LAYOUTS[station.kind]
    for i = 1, #layout do
        local name = station.inputs[i] and station.inputs[i].item or false
        if same and self.shownParts[i] ~= name then
            same = false
        end
    end
    if not same then
        self.shownKind, self.shownParts = station.kind, {}
        for i = 1, #layout do
            self.shownParts[i] = station.inputs[i] and station.inputs[i].item or false
        end
        self.shownTool = ArcaneTables.output(station)
        self.shownLines = self.shownTool and Tools.effectLines(Tools.effect({mainHand = self.shownTool})) or nil
    end
    return self.shownTool, self.shownLines
end


function ArcanePanel:hoveredStack(block)
    -- What is in the slot under the mouse, the output shows what the parts would make
    if self.hovered == "output" then
        return (self:shown(block.arcane))
    elseif self.hovered ~= nil then
        return block.arcane.inputs[self.hovered] or nil
    end
    return nil
end


function ArcanePanel:size()
    return W, H
end


function ArcanePanel:update(x, y, windowW, windowH, block)
    local station = block.arcane
    Slab.BeginWindow("ArcaneTable", {
        Title = "Arcane Table", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        sheet:begin(w, h)
        -- Wand, staff or another kind, the selected one is lit
        for i, kind in ipairs(kindsInOrder()) do
            local selected = station.kind == kind
            if sheet:button(kind, (i - 1) * 118, 0, 110, 28, {selected = selected}) and not selected then
                local ok, reason = ArcaneTables.setKind(station, kind)
                self.hint = reason
            end
        end
        self:handleMouse(station, 0, BENCH_Y)
        self:draw(station, 0, BENCH_Y)
        sheet:wrapped(self.hint or "Put a tool in the output to take it apart", 0, BENCH_Y + BENCH_H + 6, BENCH_W, HINT_COLOR)

        -- What the finished tool would do in the main hand
        local left = BENCH_W + 26
        w = w - left
        local tool, lines = self:shown(station)
        if tool ~= nil then
            local top = sheet:heading("What it does", left, 0, w)
            top = sheet:wrapped(Items.stackName(tool), left, top, w, OUTPUT_EDGE)
            for i, line in ipairs(lines) do
                local color = line.good == true and GOOD_COLOR or (line.good == false and BAD_COLOR or HINT_COLOR)
                top = sheet:wrapped(line.text, left, top, w, color)
            end
        else
            -- What each slot takes and whether it is filled
            local top = sheet:heading("It needs", left, 0, w)
            for i, part in ipairs(Tools.LAYOUTS[station.kind]) do
                local stack = station.inputs[i]
                top = sheet:row(LABELS[part] or part, stack and sheet:fit(Items.stackName(stack), w - 110) or "Empty", left, top, w,
                    stack and GOOD_COLOR or HINT_COLOR)
            end
            sheet:wrapped("Fill the slots, then take the " .. station.kind:lower(), left, top + 10, w, HINT_COLOR)
        end
        sheet:finish()
    Slab.EndWindow()
end


function ArcanePanel:slotAt(station, mx, my)
    -- Input index or "output" under a point of the bench, nil for none
    local half = CELL / 2
    for i, spot in ipairs(spots(station)) do
        if math.abs(mx - spot[1]) < half and math.abs(my - spot[2]) < half then
            return i
        end
    end
    if math.abs(mx - OUTPUT_SPOT[1]) < half and math.abs(my - OUTPUT_SPOT[2]) < half then
        return "output"
    end
    return nil
end


function ArcanePanel:shiftIn(block, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick): a part into the first empty slot it fits, a
    -- whole tool taken apart when the slots are empty. Returns how many went in, and true when the table answered for
    -- it even though nothing went in(a tool while parts are in the slots: the hint says why, it isnt equipped instead)
    local station = block.arcane
    local item = ITEM_REGISTRY[stack.item]
    if item == nil then
        return 0
    elseif item.tool ~= nil then
        local left, hint = ArcaneTables.clickOutput(station, Items.copy(stack, 1))
        if left ~= nil then
            self.hint = hint
            return 0, true
        end
        return 1
    end
    for i = 1, #station.inputs do
        if not station.inputs[i] and Tools.fits(station.kind, i, stack.item) then
            station.inputs[i] = Items.copy(stack, 1)
            return 1
        end
    end
    return 0
end


function ArcanePanel:shiftOut(station, hovered)
    -- Shift+click on a slot: its part, or the finished tool, goes to the inventory. Returns a hint when it cant
    local inventory = self.screen.owner.inventory
    if hovered == "output" then
        local tool = ArcaneTables.output(station)
        if tool == nil then
            return nil
        end
        if Inventories.addStack(inventory, tool) > 0 then
            return "No room in the inventory"
        end
        ArcaneTables.clickOutput(station, nil)      -- Uses up the parts
        return nil
    end
    local part = station.inputs[hovered]
    if part and Inventories.addStack(inventory, part) == 0 then
        station.inputs[hovered] = false
    elseif part then
        return "No room in the inventory"
    end
    return nil
end


function ArcanePanel:handleMouse(station, ox, oy)
    local sheet = self.sheet
    self.hovered = sheet:over(ox, oy, BENCH_W, BENCH_H) and self:slotAt(station, sheet.mx - ox, sheet.my - oy) or nil
    if self.hovered == nil or not (Slab.IsMouseClicked(1) or Slab.IsMouseClicked(2)) then
        return
    end
    local screen = self.screen
    local hint
    if Slab.IsMouseClicked(1) and screen.held == nil and love.keyboard.isDown("lshift", "rshift") then
        self.hint = self:shiftOut(station, self.hovered)
        return
    end
    if self.hovered == "output" then
        screen.held, hint = ArcaneTables.clickOutput(station, screen.held)
    else
        screen.held, hint = ArcaneTables.clickInput(station, self.hovered, screen.held)
    end
    self.hint = hint
end


local function drawSlot(x, y, stack, edge, label)
    -- A slot centered on x, y with its stack, or what goes in it when empty
    Theme.slot(x - CELL / 2 + 2, y - CELL / 2 + 2, CELL - 4, CELL - 4, edge ~= SLOT_EDGE and edge or nil)
    if stack then
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(stack.item, x - ICON / 2, y - ICON / 2, ICON, stack)
    elseif label ~= nil then
        local font = love.graphics.getFont()
        local scale = font:getWidth(label) <= CELL - 8 and 1 or 0.5
        love.graphics.setColor(LABEL_COLOR)
        love.graphics.print(label, x - font:getWidth(label) * scale / 2, y - font:getHeight() * scale / 2, 0, scale, scale)
    end
end


function ArcanePanel:draw(station, ox, oy)
    love.graphics.push("all")
    love.graphics.translate(ox, oy)

    -- The outline of the tool behind its slots
    local list = spots(station)
    love.graphics.setColor(SHAPE_COLOR)
    love.graphics.setLineWidth(10)
    for i, points in ipairs(Tools.KINDS[station.kind].bench.outline) do
        love.graphics.line(points)
    end
    -- Arrow to the output
    love.graphics.setLineWidth(3)
    love.graphics.line(OUTPUT_SPOT[1] - 50, OUTPUT_SPOT[2], OUTPUT_SPOT[1] - 30, OUTPUT_SPOT[2])
    love.graphics.polygon("fill", OUTPUT_SPOT[1] - 30, OUTPUT_SPOT[2] - 6, OUTPUT_SPOT[1] - 30, OUTPUT_SPOT[2] + 6, OUTPUT_SPOT[1] - 24, OUTPUT_SPOT[2])

    local layout = Tools.LAYOUTS[station.kind]
    for i, spot in ipairs(list) do
        drawSlot(spot[1], spot[2], station.inputs[i], self.hovered == i and HOVER_EDGE or SLOT_EDGE, LABELS[layout[i]])
    end
    local tool = self:shown(station)
    drawSlot(OUTPUT_SPOT[1], OUTPUT_SPOT[2], tool, self.hovered == "output" and HOVER_EDGE or (tool and OUTPUT_EDGE or SLOT_EDGE), nil)
    love.graphics.pop()
end

return ArcanePanel
