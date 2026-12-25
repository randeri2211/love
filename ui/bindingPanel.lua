local Slab = require "libraries.Slab"
local Sheet = require "ui.sheet"
local SlotWidget = require "ui.slotWidget"
local SpellView = require "ui.spellView"
local Sets = require "items.sets"
local Equipments = require "items.equipments"
local ManaNetwork = require "world_utils.manaNetwork"
local Items = require "items.items"
local Orders = require "items.orders"
local PixelFont = require "ui.pixelFont"
local Theme = require "ui.theme"

-- The Binding Stone screen, shown in the middle while a stone is open(see CharacterScreen). Three pages:
-- its helper's jobs in the order it does them, the spell it was taught from its owner's spellbook and where it goes,
-- its gear and what that adds up to,
-- and its crafting orders(see items/orders): what to make, from and into which chest, how many
local BindingPanel = {}

local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad
local TITLE_COLOR = Theme.COLORS.gold
local KIND_COLORS = {good = GOOD_COLOR, bad = BAD_COLOR, wait = HINT_COLOR}
local KEEP = {false, 1, 5, 10, 20, 50, 100, 200, 500, 1000}     -- How many an order can be told to keep, false for no end
local LOOK_AGAIN = 0.5      -- Seconds between looks at the chests and stations in the area
local JOBS = {guard = "Guard", harvest = "Harvest", grow = "Grow", craft = "Craft"}
local POINT_SIZE = 9        -- Pixels, the ring of a point in the world
local PAGES = {{"helper", "Helper"}, {"gear", "Gear"}, {"orders", "Crafting"}}
local W, H = 880, 600       -- The window
local TOP = 44              -- Where a page starts, under the tabs
local SPELL_X, SPELL_W = 288, 280       -- The spell in the middle of the helper's page
local PATROL_X = 592
local STAGE_H = 210         -- The spell's circle
local TEACH_ROW = 26        -- A spell to teach
local GEAR_ROW = 54
local ORDER_W, ORDER_H = 490, 126
local ORDERS_SHOWN = 4      -- At once, more are scrolled to
local NEW_X = 520           -- What can be ordered, right of the orders
local CELL, ICON, COLUMNS = 46, 32, 7
local SCROLL_STEP = 46
local ROWS = {ARMOR_SLOTS, HAND_SLOTS}      -- The slots it has


function BindingPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.hint = nil        -- Why the last thing tried didnt work
    panel.sheet = Sheet:new("BindingPage")
    panel.page = "helper"   -- or "gear" or "orders"
    panel.teaching = false  -- The spells to teach are listed
    panel.scroll = 0        -- Of the list under the mouse: the spells to teach, or what can be ordered
    panel.ordersFrom = 0    -- The orders scrolled past
    panel.hovered = nil     -- The stack under the mouse, for its tooltip
    panel.marking = false   -- Its points are being set by clicks in the world(see mark)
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


function BindingPanel:size()
    return W, H
end


function BindingPanel:hoveredStack()
    return self.hovered
end


function BindingPanel:wheel(dy)
    -- The lists scroll wherever the mouse is on the page, the orders when it is over them
    if self.page == "orders" and (self.sheet.mx or 0) < NEW_X - 10 then
        self.ordersFrom = self.ordersFrom - (dy > 0 and 1 or -1)
        return true
    end
    if self.page == "orders" or self.teaching then
        self.scroll = self.scroll - dy * SCROLL_STEP
        return true
    end
    return false
end


-- Its spell
function BindingPanel.spellRows(spell, level, equipment)
    -- What the spell does when a helper of that level with that gear casts it: a list of {name, value, bad}
    local stats, one = ENTITY_REGISTRY.Helper.statsAt(level, equipment)
    one.combatStats = stats
    return SpellView.rows(spell, one, not ENTITY_REGISTRY.Helper.fights(spell))
end


function BindingPanel:spell(stone, level, h)
    -- Its circle with what it does under it, or the spells to teach: the one under the mouse shows its circle
    local sheet = self.sheet
    local y = sheet:heading("Spell", SPELL_X, TOP, SPELL_W)
    local stageY = y
    local entry = stone.spells[1]
    y = y + STAGE_H + 6
    local listed = self.teaching or entry == nil
    local shown = entry
    if entry ~= nil then
        sheet:text(sheet:fit(entry.name, SPELL_W), SPELL_X, y, GOOD_COLOR)
        y = y + Sheet.LINE + 4
        local half = math.floor((SPELL_W - 8) / 2)
        if sheet:button("Teach another", SPELL_X, y, half, 26, {selected = self.teaching}) then
            self.teaching, self.scroll, self.hint = not self.teaching, 0, nil
        end
        if sheet:button("Forget", SPELL_X + half + 8, y, half, 26) then
            stone:forget(1)
            self.teaching, self.scroll, self.hint = false, 0, nil
        end
        y = y + 34
    else
        sheet:text("Teach it one of your spells", SPELL_X, y, HINT_COLOR)
        y = y + Sheet.LINE + 4
    end
    if listed then
        shown = self:teachList(stone, level, y, h) or shown
    else
        y = SpellView.runes(sheet, entry.spell, SPELL_X, y, SPELL_W)
        SpellView.stats(sheet, BindingPanel.spellRows(entry.spell, level, stone.equipment), SPELL_X, y, SPELL_W, h)
    end
    SpellView.circle(shown and shown.spell, SPELL_X, stageY, SPELL_W, STAGE_H)
end


function BindingPanel:teachList(stone, level, top, h)
    -- The owner's spells that fit from top down, returns the one under the mouse
    local sheet = self.sheet
    local spells = self.screen.owner.spellbook.spells
    local rows = math.floor((h - top) / TEACH_ROW)
    self.scroll = math.max(0, math.min(self.scroll, (#spells - rows) * SCROLL_STEP))
    local first = math.floor(self.scroll / SCROLL_STEP + 0.5)
    local over = nil
    for i = 1, math.min(rows, #spells) do
        local entry = spells[first + i]
        local y = top + (i - 1) * TEACH_ROW
        local ok, reason = stone:canTeach(entry.spell, level)
        if sheet:over(SPELL_X, y, SPELL_W, TEACH_ROW) then
            over = entry
        end
        if sheet:button(sheet:fit(entry.name, SPELL_W - 24), SPELL_X, y, SPELL_W, TEACH_ROW - 3, {align = "left"}) then
            self.hint = reason
            if ok then
                stone:teach(entry.name, entry.spell)
                self.teaching, self.scroll = false, 0
            end
        end
        if not ok then
            sheet:text("x", SPELL_X, y + 1, BAD_COLOR, "right", SPELL_W - 8)
        end
    end
    return over
end


-- Its gear
function BindingPanel:gearPage(stone, level, w, h)
    local sheet = self.sheet
    local y = sheet:heading("Gear", 0, TOP, 420)
    for i, list in ipairs(ROWS) do
        for j, slot in ipairs(list) do
            local before = stone.equipment[slot.name]
            local after, reason, over = SlotWidget.update(sheet, before, 0, y, self.screen,
                function(stack) return stack.count == 1 and stone:canWear(slot.name, stack) end)
            stone.equipment[slot.name] = after or false
            if over then
                self.hovered = before or nil
            end
            if (after or false) ~= before then
                self.hint = nil
                stone:changed()
            end
            self.hint = reason or self.hint
            local worn = stone.equipment[slot.name]
            sheet:text(slot.label, CELL + 12, y + 2, HINT_COLOR)
            sheet:text(worn and sheet:fit(Items.stackName(worn), 350) or "Empty", CELL + 12, y + 22, not worn and HINT_COLOR or nil)
            y = y + GEAR_ROW
        end
    end
    sheet:wrapped("Shift+click gear in the bag to put it on, or in here to take it off", 0, y + 8, 420, HINT_COLOR)

    local x = 460
    local stats, one = ENTITY_REGISTRY.Helper.statsAt(level, stone.equipment)
    y = sheet:heading("With this gear", x, TOP, w - x)
    y = sheet:row("Health", string.format("%d", one.hpBar.maxHP), x, y, w - x)
    y = sheet:row("Defense", string.format("%d", stats.defense), x, y, w - x)
    y = sheet:row("Mana", string.format("%d", one.manaBar.maxMana), x, y, w - x)
    y = sheet:row("Spell damage", string.format("%d%%", stats.spellDamage * 100 + 0.5), x, y, w - x)
    y = sheet:row("Max complexity", string.format("%d", stats.maxComplexity), x, y, w - x)
    for i, bonus in ipairs(Sets.active(stone.equipment)) do
        y = sheet:wrapped(string.format("%s set %d: %s", bonus.set.title, bonus.pieces, table.concat(bonus.effect.text, ", ")),
            x, y + 6, w - x, GOOD_COLOR)
    end
    local entry = stone.spells[1]
    if entry ~= nil and entry.spell:getParams().complexity > stats.maxComplexity then
        sheet:wrapped(entry.name .. " is too complex for it with this gear", x, y + 10, w - x, BAD_COLOR)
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


function BindingPanel:chestChoice(stone, current, any, x, y, w)
    -- Goes through the chests in the area with arrows, any first. Returns the picked one's map cell(false for any)
    local chests = self.places.chests
    local chest = current and Orders.chestAt(self.places, current)
    local at = 0
    for i, each in ipairs(chests) do
        if each == chest then
            at = i
        end
    end
    local step = self.sheet:pick(not current and any or chest and chestLabel(stone, chest, true) or "Gone", x, y, w)
    if step ~= 0 then
        at = (at + step) % (#chests + 1)
        return at > 0 and {x = chests[at].mx, y = chests[at].my} or false
    end
    if chest and self.sheet:over(x, y, w, 24) and chest.customName then
        self.note = chest.customName .. ": " .. whereIs(stone, chest)
    end
    return current
end


-- Its crafting orders
function BindingPanel:ordersPage(stone, w, h)
    self:look(stone)
    local sheet = self.sheet
    local helper = helperOf(stone)
    local states = helper ~= nil and helper.orderStates or {}
    local top = sheet:heading("Orders, the first one goes first", 0, TOP, ORDER_W)
    local remove, up = nil, nil
    self.ordersFrom = math.max(0, math.min(self.ordersFrom, #stone.orders - ORDERS_SHOWN))
    sheet:scrollbar(self.ordersFrom * ORDER_H, #stone.orders * ORDER_H, ORDER_W + 10, top, ORDERS_SHOWN * ORDER_H - 8)
    for i = self.ordersFrom + 1, math.min(#stone.orders, self.ordersFrom + ORDERS_SHOWN) do
        local order = stone.orders[i]
        local make = Orders.find(order.make)
        local y = top + (i - 1 - self.ordersFrom) * ORDER_H
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(make.output, 0, y, ICON)
        sheet:text(sheet:fit(Items.displayName(make.output) .. (make.count > 1 and " x" .. make.count or ""), 370), 42, y + 6, TITLE_COLOR)
        if sheet:button("^", ORDER_W - 56, y + 4, 24, 24, {disabled = i == 1}) then
            up = i
        end
        if sheet:button("x", ORDER_W - 26, y + 4, 24, 24) then
            remove = i
        end
        y = y + 38
        sheet:text("From", 0, y + 2)
        order.from = self:chestChoice(stone, order.from, "Any chest", 52, y, 194)
        sheet:text("To", 262, y + 2)
        order.to = self:chestChoice(stone, order.to, "Any chest", 294, y, 194)
        y = y + 30
        local at = 1
        for j, keep in ipairs(KEEP) do
            if keep and order.keep and keep <= order.keep then
                at = j
            end
        end
        local step = sheet:pick(order.keep and "Keep " .. order.keep or "No limit", 52, y, 194)
        if step ~= 0 then
            order.keep = KEEP[math.max(1, math.min(#KEEP, at + step))]
        end
        local state = states[i]
        local text, color = "...", HINT_COLOR
        if type(state) == "table" and state.text ~= nil then
            text, color = tostring(state.text), KIND_COLORS[state.kind] or HINT_COLOR
        end
        sheet:text(sheet:fit(text, ORDER_W - 262), 262, y + 2, color)
    end
    if #stone.orders == 0 then
        sheet:wrapped("It takes from chests, makes things at the stations in its area and puts them in a chest", 0, top, ORDER_W, HINT_COLOR)
    end
    if remove ~= nil then
        table.remove(stone.orders, remove)
    elseif up ~= nil then
        stone.orders[up], stone.orders[up - 1] = stone.orders[up - 1], stone.orders[up]
    end
    self:addOrder(stone, NEW_X, w - NEW_X, h)
end


function BindingPanel:look(stone)
    -- The chests and stations in the area, looked for now and then
    local now = love.timer.getTime()
    if self.places == nil or self.placesOf ~= stone or now - self.lookedAt > LOOK_AGAIN then
        self.places, self.placesOf, self.lookedAt = Orders.places(stone), stone, now
    end
end


local function guardText(stone)
    -- When it fights, it depends on what comes before it
    local rank = stone:rank("guard")
    for i, job in ipairs(stone.jobs) do
        if i < rank and stone:does(job.kind) then
            return "Fights when there is nothing above to do, or when it is hurt"
        end
    end
    return "Fights whatever comes into its area"
end


function BindingPanel:jobs(stone, w, h)
    -- What it does, first to last: each can be moved up or turned off
    local sheet = self.sheet
    local helper = helperOf(stone)
    local states = helper ~= nil and helper.jobStates or {}
    local locked, raise, shown = {}, nil, 0
    local y = sheet:heading("Jobs, the first one goes first", 0, TOP, w)
    for i, job in ipairs(stone.jobs) do
        if stone:can(job.kind) then
            shown = shown + 1
            if sheet:button("^", 0, y, 24, 24, {disabled = shown == 1}) then
                raise = job.kind
            end
            if sheet:check(JOBS[job.kind], job.on, 34, y + 2) then
                stone:turn(job.kind, not job.on)
            end
            y = y + 28
            local state = states[job.kind]
            local text, color = "...", HINT_COLOR
            if not job.on then
                text = "Turned off"
            elseif job.kind == "guard" then
                text, color = guardText(stone), GOOD_COLOR
            elseif type(state) == "table" and state.text ~= nil then
                text, color = tostring(state.text), KIND_COLORS[state.kind] or HINT_COLOR
            end
            y = sheet:wrapped(text, 34, y, w - 34, color)
            if job.kind == "harvest" and job.on then
                self:look(stone)
                sheet:text("To", 34, y + 4)
                stone.harvestTo = self:chestChoice(stone, stone.harvestTo, "Any chest", 64, y + 2, w - 64)
                y = y + 28
            end
            y = y + 8
        else
            table.insert(locked, JOBS[job.kind])
        end
    end
    if raise ~= nil then
        stone:raise(raise)
    end
    if #locked > 0 then
        sheet:wrapped("The runes in its spell unlock more: Damage to guard, Harvest and Grow for crops and trees", 0, y + 4, w, HINT_COLOR)
    end
end


function BindingPanel:addOrder(stone, x, w, h)
    -- What can be made by hand or at a station in the area, by category
    local sheet = self.sheet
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
    local at = 1
    for i, category in ipairs(categories) do
        if category == self.category then
            at = i
        end
    end
    local y = sheet:heading("New order", x, TOP, w)
    local step = sheet:pick(categories[at], x, y, w)
    if step ~= 0 then
        at, self.scroll = (at - 1 + step) % #categories + 1, 0
    end
    self.category = categories[at]
    y = y + 34

    local full = #stone.orders >= stone.info.orders
    local viewH = h - y - Sheet.LINE * 3 - 8
    local makes = inCategory[self.category]
    self.scroll = math.max(0, math.min(self.scroll, math.ceil(#makes / COLUMNS) * CELL - viewH))
    local hovered = nil
    love.graphics.push("all")
    love.graphics.setScissor(x + Sheet.PAD_X, y + Sheet.PAD_Y, w, viewH)
    for i, make in ipairs(makes) do
        local cx = x + (i - 1) % COLUMNS * CELL
        local cy = y + math.floor((i - 1) / COLUMNS) * CELL - self.scroll
        local over = sheet:over(x, y, w, viewH) and sheet:over(cx, cy, CELL, CELL)
        if over then
            hovered = make
        end
        if cy + CELL > y and cy < y + viewH then
            Theme.slot(cx + 2, cy + 2, CELL - 4, CELL - 4, over and not full and Theme.COLORS.slotHover or nil)
            love.graphics.setColor(1, 1, 1, full and 0.35 or 1)
            Items.drawIcon(make.output, cx + (CELL - ICON) / 2, cy + (CELL - ICON) / 2, ICON)
        end
    end
    love.graphics.pop()
    y = y + viewH + 8
    if hovered ~= nil then
        sheet:text(sheet:fit(Items.displayName(hovered.output) .. (hovered.count > 1 and " x" .. hovered.count or ""), w), x, y, TITLE_COLOR)
        sheet:wrapped("From " .. inputsOf(hovered), x, y + Sheet.LINE, w, HINT_COLOR)
        if Slab.IsMouseClicked(1) and not full then
            table.insert(stone.orders, Orders.new(hovered))
            self.ordersFrom = #stone.orders     -- Down to the new one
        end
    else
        sheet:wrapped(full and "It remembers " .. stone.info.orders .. " orders, take one away first" or "Click one to order it", x, y, w, HINT_COLOR)
    end
end


-- Its patrol
local function lostPoints(stone)
    -- The points its helper cant get to, as number -> true
    local helper, lost = helperOf(stone), {}
    if helper ~= nil then
        for i, index in ipairs(helper.remote and (helper.pointsLost or {}) or helper:lostPoints()) do
            lost[index] = true
        end
    end
    return lost
end


function BindingPanel:patrol(stone, x, w)
    -- Where it walks when it has nothing to do, how far it goes, and what fills its mana
    local sheet = self.sheet
    local count = #stone.points
    local y = sheet:heading("Patrol", x, TOP, w)
    y = sheet:wrapped(count == 0 and "Walks anywhere in its area" or count == 1 and "Stands at its post"
        or "Walks between " .. count .. " points", x, y, w)
    for i in pairs(lostPoints(stone)) do
        if i <= count then
            y = sheet:wrapped("No way to point " .. i, x, y, w, BAD_COLOR)
        end
    end
    if sheet:button("Set patrol points", x, y + 4, w, 28, {disabled = self.screen.held ~= nil}) then
        self.marking, self.hint = true, nil
    end
    y = sheet:heading("Area", x, y + 50, w)
    local step = sheet:pick(stone.radius .. " of " .. stone.info.range .. " tiles", x, y, w)
    if step ~= 0 then
        stone:setRadius(stone.radius + step * 2)
    end
    y = sheet:heading("Mana", x, y + 44, w)
    local node = stone:network()
    if stone.resting then
        y = sheet:wrapped("Called back: no mana for its upkeep", x, y, w, BAD_COLOR)
    end
    y = sheet:row("Upkeep", stone.free and "Free" or string.format("%g a second", HELPER_UPKEEP), x, y, w)
    if node ~= nil then
        sheet:row("Your network", string.format("%d", ManaNetwork.stored(node)), x, y, w, GOOD_COLOR)
    elseif stone.free then
        sheet:wrapped("Your first helper. A mana network near the stone fills it faster", x, y, w, HINT_COLOR)
    else
        sheet:wrapped("Needs your mana network near the stone", x, y, w, HINT_COLOR)
    end
end


function BindingPanel:mark(stone)
    -- Instead of the whole screen while its points are set, so the world can be seen and clicked(under the health bars, out of the way). The stone stays open,
    -- so a joined player's points reach the host like everything else its screen changes(see network/screenSync)
    local w, h = 420, 150
    Slab.BeginWindow("PatrolPoints", {
        Title = "Patrol points", X = 20, Y = 125, W = w, H = h,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        Slab.Textf("Click where it should walk, in order. Click a point to take it away. One point is a post it stands at.",
            {W = w - TEXT_WRAP_MARGIN, Color = HINT_COLOR})
        Slab.Text(string.format("%d of %d points", #stone.points, HELPER_POINTS))
        if self.hint ~= nil then
            Slab.SameLine()
            Slab.Text("  " .. self.hint, {Color = BAD_COLOR})
        end
        if Slab.Button("Done", {W = 120}) then
            self:stopMarking()
        end
        Slab.SameLine()
        if Slab.Button("Clear", {W = 120, Disabled = #stone.points == 0}) and #stone.points > 0 then
            stone.points, self.hint = {}, nil
        end
    Slab.EndWindow()
    if self.marking and Slab.IsVoidClicked(1) then
        local x, y = mouseToLove()
        local _, why = stone:mark(math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE))
        self.hint = why
    end
end


function BindingPanel:stopMarking()
    self.marking, self.hint = false, nil
end


function BindingPanel:drawWorld(stone)
    -- Its points in the world while its screen is open, numbered and joined in the order it walks them, and its area
    -- while they are set
    local lost, places = lostPoints(stone), {}
    love.graphics.push("all")
    love.graphics.setLineWidth(2)
    for i, point in ipairs(stone.points) do
        local tx, ty = stone:pointTile(point)
        places[i] = {x = (tx + 0.5) * TILE_SIZE, y = (ty + 0.5) * TILE_SIZE}
    end
    love.graphics.setColor(HELPER_COLOR[1], HELPER_COLOR[2], HELPER_COLOR[3], 0.35)
    if self.marking then
        local area = stone:area()
        love.graphics.rectangle("line", area[1] * TILE_SIZE, area[2] * TILE_SIZE,
            (area[3] - area[1] + 1) * TILE_SIZE, (area[4] - area[2] + 1) * TILE_SIZE)
    end
    for i, place in ipairs(places) do
        local after = places[i % #places + 1]
        if #places > 2 or i < #places then
            love.graphics.line(place.x, place.y, after.x, after.y)
        end
    end
    for i, place in ipairs(places) do
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.circle("fill", place.x, place.y, POINT_SIZE)
        love.graphics.setColor(lost[i] and BAD_COLOR or HELPER_COLOR)
        love.graphics.circle("line", place.x, place.y, POINT_SIZE)
        PixelFont.print(tostring(i), place.x + 1, place.y - PixelFont.capHeight(1) / 2, 1, "center")
    end
    love.graphics.pop()
end


function BindingPanel:update(x, y, windowW, windowH, stone)
    Slab.BeginWindow("BindingStone", {
        Title = Items.displayName(stone.name), X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        local level = stone.levelFor(self.screen.owner)
        self.hovered, self.note = nil, nil
        sheet:begin(w, h)
        for i, page in ipairs(PAGES) do
            if sheet:button(page[2], (i - 1) * 138, 0, 130, 28, {selected = self.page == page[1]}) then
                self.page, self.scroll, self.teaching, self.hint = page[1], 0, false, nil
            end
        end
        local page = self.page
        if page == "orders" then
            self:ordersPage(stone, w, h)
        elseif page == "gear" then
            self:gearPage(stone, level, w, h)
        else
            self:jobs(stone, SPELL_X - 20, h)
            self:spell(stone, level, h)
            self:patrol(stone, PATROL_X, w - PATROL_X)
        end
        if self.hint ~= nil or self.note ~= nil then
            sheet:text(sheet:fit(self.hint or self.note, w - 430), 424, 4, self.hint and BAD_COLOR or HINT_COLOR, "right", w - 424)
        else
            sheet:text("Level " .. level .. " helper", 424, 4, HINT_COLOR, "right", w - 424)
        end
        sheet:finish()
    Slab.EndWindow()
end

return BindingPanel
