local Slab = require "libraries.Slab"
local SlotWidget = require "ui.slotWidget"
local Equipments = require "items.equipments"
local ManaNetwork = require "world_utils.manaNetwork"
local Items = require "items.items"
local Orders = require "items.orders"

-- The Binding Stone screen, shown where the character stats are while a stone is open(see CharacterScreen):
-- what its helper does, the spells it was taught from its owner's spellbook, its gear, and how far from the stone it goes
-- Its second page has the helper's crafting orders(see items/orders): what to make, from and into which chest, how many
local BindingPanel = {}

local HINT_COLOR = {0.6, 0.62, 0.7, 1}
local GOOD_COLOR = {0.6, 1, 0.6, 1}
local BAD_COLOR = {1, 0.5, 0.5, 1}
local TITLE_COLOR = {1, 0.83, 0.42, 1}
local KIND_COLORS = {good = GOOD_COLOR, bad = BAD_COLOR, wait = HINT_COLOR}
local KEEP = {false, 1, 5, 10, 20, 50, 100, 200, 500, 1000}     -- How many an order can be told to keep, false for no end
local LOOK_AGAIN = 0.5      -- Seconds between looks at the chests and stations in the area
local ROWS = {ARMOR_SLOTS, HAND_SLOTS}      -- The slots it has


function BindingPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.hint = nil        -- Why the last thing tried didnt work
    panel.page = "helper"   -- or "orders"
    panel.category = nil    -- Of the list of things to order
    return panel
end


function BindingPanel:shiftIn(stone, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick): gear into its first empty slot it fits
    for i, list in ipairs(ROWS) do
        for j, slot in ipairs(list) do
            if not stone.equipment[slot.name] and stone:canWear(slot.name, stack) then
                stone.equipment[slot.name] = require("items.items").copy(stack, 1)
                stone:changed()
                return 1, true
            end
        end
    end
    -- Gear that doesnt fit stays in the bag instead of going on the player
    return 0, Equipments.slotFor(stack, stone.equipment) ~= nil
end


function BindingPanel:spells(stone, level, wrap)
    Slab.Text(string.format("Spells  %d/%d", #stone.spells, HELPER_SPELLS))
    for i, entry in ipairs(stone.spells) do
        Slab.PushID("forget" .. i)      -- The same label on every row
        local forget = Slab.Button("x", {W = 24})
        Slab.PopID()
        if forget then
            stone:forget(i)
            self.hint = nil
            break
        end
        Slab.SameLine()
        Slab.Text(entry.name, {Color = GOOD_COLOR})
    end
    if #stone.spells < HELPER_SPELLS and Slab.BeginComboBox("TeachSpell", {Selected = "Teach a spell", W = math.min(wrap, 220)}) then
        for i, entry in ipairs(self.screen.owner.spellbook.spells) do
            if Slab.TextSelectable(entry.name) then
                local ok, reason = stone:canTeach(entry.spell, level)
                self.hint = reason
                if ok then
                    stone:teach(entry.name, entry.spell)
                end
            end
        end
        Slab.EndComboBox()
    end
end


function BindingPanel:gear(stone)
    for i, list in ipairs(ROWS) do
        for j, slot in ipairs(list) do
            if j > 1 then
                Slab.SameLine()
            end
            local before = stone.equipment[slot.name]
            local after, reason = SlotWidget.update("Helper" .. slot.name, before, self.screen,
                function(stack) return stack.count == 1 and stone:canWear(slot.name, stack) end, slot.label)
            stone.equipment[slot.name] = after or false
            if reason ~= nil then
                self.hint = reason
            end
            if (after or false) ~= before then
                self.hint = reason
                stone:changed()
            end
        end
    end
end


local function whereIs(stone, block)
    -- "3 left, 2 up": where a chest is from the stone
    local dx, dy = block.mx - stone.mx, block.my - stone.my
    local parts = {}
    if dx ~= 0 then
        table.insert(parts, math.abs(dx) .. (dx < 0 and " left" or " right"))
    end
    if dy ~= 0 then
        table.insert(parts, math.abs(dy) .. (dy > 0 and " up" or " down"))
    end
    return table.concat(parts, ", ")
end


local function chestLabel(stone, chest, short)
    -- By the name a player gave it, with where it is unless short
    if chest.customName then
        return short and chest.customName or chest.customName .. "  (" .. whereIs(stone, chest) .. ")"
    end
    return whereIs(stone, chest)
end


local function inputsOf(make)
    local inputs = {}
    for i, input in ipairs(make.inputs) do
        inputs[i] = input.count .. " " .. Orders.inputName(input)
    end
    return table.concat(inputs, ", ")
end


local function helperOf(stone)
    for i, helper in ipairs(map.helpers.list) do
        local at = helper.stoneAt
        if helper.stone == stone or (at ~= nil and at.x == stone.mx and at.y == stone.my) then
            return helper
        end
    end
    return nil
end


function BindingPanel:chestChoice(id, stone, current, any, w)
    -- A list of the chests in the area, returns the picked one's map cell(false for any)
    local chest = current and Orders.chestAt(self.places, current)
    local selected = not current and any or chest and chestLabel(stone, chest, true) or "Gone"
    if Slab.BeginComboBox(id, {Selected = selected, W = w}) then
        if Slab.TextSelectable(any) then
            current = false
        end
        for i, each in ipairs(self.places.chests) do
            if Slab.TextSelectable(chestLabel(stone, each)) then
                current = {x = each.mx, y = each.my}
            end
        end
        Slab.EndComboBox()
    end
    return current
end


function BindingPanel:ordersPage(stone, wrap)
    local now = love.timer.getTime()
    if self.places == nil or self.placesOf ~= stone or now - self.lookedAt > LOOK_AGAIN then
        self.places, self.placesOf, self.lookedAt = Orders.places(stone), stone, now
    end
    local helper = helperOf(stone)
    local states = helper ~= nil and helper.orderStates or {}
    Slab.Textf("It takes from chests, makes things at the stations in its area and puts them in a chest. The first order goes first",
        {W = wrap, Color = HINT_COLOR})
    Slab.NewLine()
    local remove, up = nil, nil
    for i, order in ipairs(stone.orders) do
        local make = Orders.find(order.make)
        Slab.PushID("order" .. i)       -- The same labels on every order
        if Slab.Button("x", {W = 24}) then
            remove = i
        end
        Slab.SameLine()
        if Slab.Button("^", {W = 24, Disabled = i == 1}) and i > 1 then
            up = i
        end
        Slab.SameLine()
        Slab.Text(Items.displayName(make.output) .. (make.count > 1 and " x" .. make.count or ""), {Color = TITLE_COLOR})
        Slab.Text("Take from")
        Slab.SameLine()
        order.from = self:chestChoice("From" .. i, stone, order.from, "Any chest", 170)
        Slab.Text("Bring to")
        Slab.SameLine()
        order.to = self:chestChoice("To" .. i, stone, order.to, "Any chest ", 170)
        local at = 1
        for j, keep in ipairs(KEEP) do
            if keep and order.keep and keep <= order.keep then
                at = j
            end
        end
        if Slab.Button("-", {W = 30}) then
            order.keep = KEEP[math.max(1, at - 1)]
        end
        Slab.SameLine()
        if Slab.Button("+", {W = 30}) then
            order.keep = KEEP[math.min(#KEEP, at + 1)]
        end
        Slab.SameLine()
        Slab.Text(order.keep and "Keep " .. order.keep .. " there" or "While there is enough")
        Slab.PopID()
        local state = states[i]
        if type(state) == "table" and state.text ~= nil then
            Slab.Textf(tostring(state.text), {W = wrap, Color = KIND_COLORS[state.kind] or HINT_COLOR})
        else
            Slab.Text("...", {Color = HINT_COLOR})
        end
        Slab.NewLine()
    end
    if remove ~= nil then
        table.remove(stone.orders, remove)
    elseif up ~= nil then
        stone.orders[up], stone.orders[up - 1] = stone.orders[up - 1], stone.orders[up]
    end
    if #stone.orders >= HELPER_ORDERS then
        Slab.Text("It remembers " .. HELPER_ORDERS .. " orders", {Color = HINT_COLOR})
        return
    end
    self:addOrder(stone, wrap)
end


function BindingPanel:addOrder(stone, wrap)
    -- What can be made by hand or at a station in the area, by category
    local categories, inCategory = {}, {}
    for i, make in ipairs(Orders.all()) do
        if make.station == nil or self.places.stations[make.station] ~= nil then
            if inCategory[make.category] == nil then
                inCategory[make.category] = {}
                table.insert(categories, make.category)
            end
            table.insert(inCategory[make.category], make)
        end
    end
    if inCategory[self.category] == nil then
        self.category = categories[1]
    end
    Slab.Text("New order")
    if Slab.BeginComboBox("OrderCategory", {Selected = self.category, W = math.min(wrap, 220)}) then
        for i, category in ipairs(categories) do
            if Slab.TextSelectable(category) then
                self.category = category
            end
        end
        Slab.EndComboBox()
    end
    local hovered = nil
    Slab.BeginListBox("OrderList" .. self.category, {W = wrap, H = 220, Clear = true})
        for i, make in ipairs(inCategory[self.category]) do
            Slab.BeginListBoxItem("Make" .. make.key)
                Slab.Text(Items.displayName(make.output) .. (make.count > 1 and " x" .. make.count or ""))
                if Slab.IsControlHovered() then
                    hovered = make
                end
                if Slab.IsListBoxItemClicked() then
                    table.insert(stone.orders, Orders.new(make))
                end
            Slab.EndListBoxItem()
        end
    Slab.EndListBox()
    Slab.Textf(hovered and "From " .. inputsOf(hovered) or "Click one to order it", {W = wrap, Color = HINT_COLOR})
end


function BindingPanel:update(x, y, w, h, stone)
    Slab.BeginWindow("BindingStone", {
        Title = "Binding Stone", X = x, Y = y, W = w, H = h,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local wrap = w - TEXT_WRAP_MARGIN
        local level = stone.levelFor(self.screen.owner)
        for i, page in ipairs({"helper", "orders"}) do
            if i > 1 then
                Slab.SameLine()
            end
            if Slab.Button(page == "helper" and "Helper" or "Crafting", {W = (wrap - 10) / 2, Disabled = self.page == page}) then
                self.page = page
            end
        end
        Slab.NewLine()
        if self.page == "orders" then
            self:ordersPage(stone, wrap)
            Slab.EndWindow()
            return
        end
        if stone:guards() then
            Slab.Textf(string.format("Its helper guards the area, level %d", level), {W = wrap, Color = GOOD_COLOR})
        else
            Slab.Textf("Its helper walks around. Teach it a spell with the Damage glyph and it guards the area", {W = wrap})
        end
        Slab.NewLine()

        self:spells(stone, level, wrap)
        Slab.NewLine()
        Slab.Text("Gear")
        self:gear(stone)
        if self.hint ~= nil then
            Slab.Textf(self.hint, {W = wrap, Color = BAD_COLOR})
        end
        local stats, one = ENTITY_REGISTRY.Helper.statsAt(level, stone.equipment)
        Slab.Text(string.format("Health %d  Defense %d", one.hpBar.maxHP, stats.defense), {Color = HINT_COLOR})
        Slab.Text(string.format("Spell damage %d%%", stats.spellDamage * 100 + 0.5), {Color = HINT_COLOR})
        Slab.Text(string.format("Mana %d  Max complexity %d", one.manaBar.maxMana, stats.maxComplexity), {Color = HINT_COLOR})
        Slab.NewLine()

        Slab.Text(string.format("Goes up to %d tiles away", stone.radius))
        if Slab.Button("-", {W = 40}) then
            stone:setRadius(stone.radius - 2)
        end
        Slab.SameLine()
        if Slab.Button("+", {W = 40}) then
            stone:setRadius(stone.radius + 2)
        end
        Slab.NewLine()
        local node = ManaNetwork.nodeNear(stone.x + stone.width / 2, stone.y + stone.height / 2)
        if node ~= nil and ManaNetwork.ownedBy(node, {name = stone.boundTo}) then
            Slab.Textf(string.format("Your network fills its mana: %d stored", ManaNetwork.stored(node)), {W = wrap, Color = GOOD_COLOR})
        else
            Slab.Textf("A mana network near the stone fills its mana faster", {W = wrap, Color = HINT_COLOR})
        end
    Slab.EndWindow()
end

return BindingPanel
