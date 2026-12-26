local Slab = require "libraries.Slab"
local Items = require "items.items"
local Crafting = require "items.crafting"
local Theme = require "ui.theme"
local Sheet = require "ui.sheet"

-- The Crafting window in the middle of the screen: categories at the left, the recipes made by hand and at the stations
-- within interaction distance as a grid of icons by tier, and at the right what the picked one needs with buttons to
-- make it. Pointing at an icon shows it at the right, a click picks it, a right click makes it once and Shift+click as
-- many as there is enough for
local CraftingPanel = {}

CraftingPanel.W, CraftingPanel.H = 880, 540     -- The window

-- Layout
local CELL = 46
local ICON = 32
local COLUMNS = 8
local TIER_H = 30
local LIST_X, LIST_W = 176, COLUMNS * CELL + 8     -- The grid, with room for its scroll bar
local DETAIL_X = LIST_X + LIST_W + 22
local AVAILABLE = "Crafting available"
local CATEGORY_W, CATEGORY_H = 154, 26
local SCROLL_STEP = 46      -- Pixels per mouse wheel step
local NEED_H = 30           -- A row of an ingredient
local LAYOUT_INTERVAL = 0.25    -- Seconds between rebuilding the list(nearby stations and what the inventories hold)
local ALL = "All"

local C = Theme.COLORS


function CraftingPanel:new(owner)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.owner = owner
    panel.sheet = Sheet:new("CraftingPage")
    panel.hovered = nil     -- Recipe under the mouse
    panel.picked = nil      -- Recipe the buttons make
    panel.category = ALL
    panel.message = nil     -- What the last craft made
    panel.scroll = 0        -- Pixels the grid is scrolled down
    panel.craftableOnly = false     -- Only show recipes there is enough for
    return panel
end


local function inputName(input)
    -- A group shows as its name("Wood"), an item as its display name
    return input.group or Items.displayName(input.item)
end


local groupIcons = {}       -- An item of each group, for its picture

local function inputIcon(input)
    if input.item ~= nil then
        return input.item
    end
    if groupIcons[input.group] == nil then
        for name, item in pairs(ITEM_REGISTRY) do
            if item.group == input.group and (groupIcons[input.group] == nil or name < groupIcons[input.group]) then
                groupIcons[input.group] = name      -- The first by name, the same one every time
            end
        end
    end
    return groupIcons[input.group]
end


function CraftingPanel:layout()
    -- Works out what the window shows: self.categories, self.cells({x, y, recipe}), self.tiers({y, name}) and self.gridH
    local stations = Crafting.nearbyStations(self.owner)
    self.stations = stations
    self.sources = Crafting.sources(self.owner)     -- Nearby chests and the inventory, what the recipes count from
    self.times = {}         -- How many times each recipe can be made
    local all, recipes = Crafting.available(stations), {}
    local seen, names = {}, {}
    for i, recipe in ipairs(all) do
        self.times[recipe] = Crafting.maxTimes(self.sources, recipe)
        local category = recipe.category or "Other"
        if not seen[category] then
            seen[category] = true
            table.insert(names, category)
        end
    end
    table.sort(names)
    table.insert(names, 1, ALL)
    self.categories = names
    if self.category ~= ALL and not seen[self.category] then
        self.category = ALL     -- Its station is out of reach now
    end
    for i, recipe in ipairs(all) do
        if (self.category == ALL or (recipe.category or "Other") == self.category) and (not self.craftableOnly or self.times[recipe] > 0) then
            table.insert(recipes, recipe)
        end
    end

    self.cells, self.tiers = {}, {}
    local y, listed = 0, {}
    for i, tier in ipairs(Crafting.grouped(recipes)) do
        table.insert(self.tiers, {y = y, name = tier.name})
        y = y + TIER_H
        local column = 0
        for j, category in ipairs(tier.categories) do
            for k, recipe in ipairs(category.recipes) do
                if column == COLUMNS then
                    column, y = 0, y + CELL
                end
                table.insert(self.cells, {x = column * CELL, y = y, recipe = recipe})
                listed[recipe] = true
                column = column + 1
            end
        end
        y = y + CELL + 6
    end
    self.gridH = y
    if self.picked == nil or not listed[self.picked] then
        -- The first one there is enough for, else the first
        self.picked = self.cells[1] and self.cells[1].recipe or nil
        for i, cell in ipairs(self.cells) do
            if self.times[cell.recipe] > 0 then
                self.picked = cell.recipe
                break
            end
        end
    end
end


function CraftingPanel:make(recipe, times)
    -- times nil: as many as there is enough for, up to a full stack of what it makes
    times = times or math.max(1, math.floor(Items.maxStack(recipe.output) / recipe.count))
    local made = Crafting.craft(self.owner, recipe, times)
    self.layoutAt = nil       -- What can be made changed
    if made > 0 then
        self.message = string.format("Made %d %s", made * recipe.count, Items.displayName(recipe.output))
    end
end


function CraftingPanel:update(x, y, holding)
    -- The Slab window, called every frame while it is open
    -- holding is true while a stack is in the hand(clicks place it, they dont craft)
    local W, H = CraftingPanel.W, CraftingPanel.H
    Slab.BeginWindow("CharacterCrafting", {
        Title = "Crafting", X = x, Y = y, W = W, H = H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        -- The list is rebuilt a few times a second or after a change here, not every frame
        local now = love.timer.getTime()
        if self.layoutAt == nil or now - self.layoutAt >= LAYOUT_INTERVAL then
            self:layout()
            self.layoutAt = now
        end
        local sheet = self.sheet
        local w, h = Sheet.inner(W, H)
        sheet:begin(w, h)
        self:drawCategories(sheet, h)
        self:drawGrid(sheet, h, holding)
        self:drawDetails(sheet, DETAIL_X, w - DETAIL_X, h)
        sheet:finish()
    Slab.EndWindow()
end


function CraftingPanel:drawCategories(sheet, h)
    for i, name in ipairs(self.categories) do
        if sheet:button(name, 0, (i - 1) * CATEGORY_H, CATEGORY_W, CATEGORY_H - 4, {selected = name == self.category, align = "left"}) then
            self.category, self.scroll, self.layoutAt = name, 0, nil
        end
    end
    if sheet:check(AVAILABLE, self.craftableOnly, 0, h - Sheet.LINE) then
        self.craftableOnly, self.scroll, self.layoutAt = not self.craftableOnly, 0, nil
    end
end


function CraftingPanel:drawGrid(sheet, h, holding)
    local viewH = h - Sheet.LINE - 10
    self.viewH = viewH
    self.scroll = math.max(0, math.min(self.scroll, self.gridH - viewH))
    local inView = sheet:over(LIST_X, 0, COLUMNS * CELL, viewH)
    self.overGrid = sheet:over(LIST_X, 0, LIST_W, viewH)

    self.hovered = nil
    for i, cell in ipairs(self.cells) do
        if inView and not holding and sheet:over(LIST_X + cell.x, cell.y - self.scroll, CELL, CELL) then
            self.hovered = cell.recipe
        end
    end

    love.graphics.push("all")
    love.graphics.setScissor(LIST_X + Sheet.PAD_X, Sheet.PAD_Y, LIST_W, viewH)
    for i, tier in ipairs(self.tiers) do
        sheet:heading(tier.name, LIST_X + 2, tier.y - self.scroll, COLUMNS * CELL - 4)
    end
    for i, cell in ipairs(self.cells) do
        local x, y = LIST_X + cell.x, cell.y - self.scroll
        if y + CELL > 0 and y < viewH then
            self:drawCell(sheet, cell.recipe, x, y)
        end
    end
    if self.gridH > viewH then
        local barH = viewH * viewH / self.gridH
        love.graphics.setColor(C.slotLight)
        love.graphics.rectangle("fill", LIST_X + LIST_W - 4, (viewH - barH) * self.scroll / (self.gridH - viewH), 4, barH)
    end
    love.graphics.pop()
    if #self.cells == 0 then
        sheet:text(self.craftableOnly and "Nothing you can make yet" or "Nothing to make here", LIST_X, viewH / 2 - Sheet.LINE / 2, C.textDim, "center", LIST_W)
    end

    -- Which stations are in reach
    local names = {}
    for name in pairs(self.stations) do
        table.insert(names, Items.displayName(name))
    end
    table.sort(names)
    local near = #names > 0 and "Near: " .. table.concat(names, ", ") or "No station nearby, by hand only"
    local _, lines = sheet.font:getWrap(near, LIST_W)
    sheet:text(#lines > 1 and string.format("Near %d stations", #names) or near, math.max(LIST_X, sheet.font:getWidth(AVAILABLE) + 40), h - Sheet.LINE, C.textDim)

    if self.hovered ~= nil then
        if Slab.IsMouseClicked(1) then
            self.picked = self.hovered
            if love.keyboard.isDown("lshift", "rshift") then
                self:make(self.hovered)
            end
        elseif Slab.IsMouseClicked(2) then
            self.picked = self.hovered
            self:make(self.hovered, 1)
        end
    end
end


local function drawCount(sheet, count, x, y)
    -- How many a recipe makes, in the corner of its icon like on a stack
    local text = tostring(count)
    local tx, ty = x + CELL - sheet.font:getWidth(text) - 4, y + CELL - sheet.font:getHeight() - 2
    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.print(text, tx + 1, ty + 1)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(text, tx, ty)
end


function CraftingPanel:drawCell(sheet, recipe, x, y)
    -- Faded when there isnt enough to make it
    local craftable = (self.times[recipe] or 0) > 0
    Theme.slot(x + 2, y + 2, CELL - 4, CELL - 4, recipe == self.hovered and C.slotHover or recipe == self.picked and C.slotSelected or nil,
        craftable and C.hotbarSlot or C.slot)
    love.graphics.setColor(1, 1, 1, craftable and 1 or 0.35)
    Items.drawIcon(recipe.output, x + (CELL - ICON) / 2, y + (CELL - ICON) / 2, ICON)
    if recipe.count > 1 then
        drawCount(sheet, recipe.count, x, y)
    end
end


function CraftingPanel:drawDetails(sheet, x, w, h)
    -- The recipe under the mouse, else the picked one
    local recipe = self.hovered or self.picked
    if recipe == nil then
        return
    end
    Theme.slot(x, 2, 60, 60)
    love.graphics.setColor(1, 1, 1, 1)
    Items.drawIcon(recipe.output, x + 6, 8, 48)
    local y = sheet:wrapped(Items.displayName(recipe.output), x + 72, 0, w - 72, C.gold)
    if recipe.count > 1 then
        sheet:text("Makes " .. recipe.count, x + 72, y)
        y = y + Sheet.LINE
    end
    y = sheet:wrapped(recipe.station and "At the " .. Items.displayName(recipe.station) or "By hand", x + 72, y, w - 72, C.textDim)

    y = sheet:heading("Needs", x, math.max(y, 62) + 12, w)
    for i, input in ipairs(recipe.inputs) do
        local have = Crafting.have(self.sources, input)
        local icon = inputIcon(input)
        if icon ~= nil then
            love.graphics.setColor(1, 1, 1, 1)
            Items.drawIcon(icon, x, y, 24)
        end
        sheet:text(inputName(input), x + 32, y + 2)
        sheet:text(have .. " / " .. input.count, x, y + 2, have >= input.count and C.good or C.bad, "right", w)
        y = y + NEED_H
    end

    -- The buttons make the picked one
    local buttonY = h - Sheet.LINE - 44
    local times = self.picked and self.times[self.picked] or 0
    local half = math.floor((w - 10) / 2)
    if sheet:button("Make " .. (self.picked and self.picked.count or 1), x, buttonY, half, 34, {disabled = times < 1}) then
        self:make(self.picked, 1)
    end
    if sheet:button("Make all", x + half + 10, buttonY, half, 34, {disabled = times < 1}) then
        self:make(self.picked)
    end
    sheet:text(self.message or "Right click makes one", x, h - Sheet.LINE, self.message and C.good or C.textDim)
end


function CraftingPanel:wheel(dy)
    -- Mouse wheel over the grid scrolls it, true when it did
    if not self.overGrid then
        return false
    end
    self.scroll = self.scroll - dy * SCROLL_STEP
    return true
end

return CraftingPanel
