local Slab = require "libraries.Slab"
local Sheet = require "ui.sheet"
local SlotWidget = require "ui.slotWidget"
local SpellView = require "ui.spellView"
local Sets = require "items.sets"
local Equipments = require "items.equipments"
local ManaNetwork = require "world_utils.manaNetwork"
local Items = require "items.items"
local Inventories = require "items.inventories"
local Orders = require "items.orders"
local PixelFont = require "ui.pixelFont"
local Theme = require "ui.theme"

-- The Mana Controller screen, shown in the middle while a controller is open(see CharacterScreen). What its network holds
-- and what goes in and out on top, its slots at the left, and for the core picked there(see entities/automatonCore) three pages:
-- its automaton's jobs in the order it does them, the spell it was taught from its owner's spellbook and where it works,
-- its gear and what that adds up to,
-- and its crafting orders(see items/orders): what to make, from and into which chest, how many
local ControllerPanel = {}

local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad
local TITLE_COLOR = Theme.COLORS.gold
local KIND_COLORS = {good = GOOD_COLOR, bad = BAD_COLOR, wait = HINT_COLOR}
local KEEP = {false, 1, 5, 10, 20, 50, 100, 200, 500, 1000}     -- How many an order can be told to keep, false for no end
local LOOK_AGAIN = 0.5      -- Seconds between looks at the chests and stations in the area
local JOBS = {guard = "Guard", harvest = "Harvest", grow = "Grow", craft = "Craft"}
local POINT_SIZE = 9        -- Pixels, the ring of a point in the world
local PAGES = {{"automaton", "Automaton"}, {"gear", "Gear"}, {"orders", "Crafting"}}
local W, H = 1090, 660      -- The window
local LIST_W = 208          -- The slots, left of the pages
local TOP_H = 44            -- The network, over everything
local SLOT_H = 74
local TOP = 44              -- Where a page starts, under the tabs
local SPELL_X, SPELL_W = 288, 280       -- The spell in the middle of the automaton's page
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


function ControllerPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.hint = nil        -- Why the last thing tried didnt work
    panel.sheet = Sheet:new("ControllerPage")
    panel.slot = nil        -- The slot that is picked
    panel.page = "automaton"   -- or "gear" or "orders"
    panel.teaching = false  -- The spells to teach are listed
    panel.scroll = 0        -- Of the list under the mouse: the spells to teach, or what can be ordered
    panel.ordersFrom = 0    -- The orders scrolled past
    panel.hovered = nil     -- The stack under the mouse, for its tooltip
    panel.marking = false   -- "points" or "spot" while those are set by clicks in the world(see mark)
    panel.category = nil    -- Of the list of things to order
    return panel
end


function ControllerPanel:picked(controller)
    -- The core its pages show, nil for an empty slot
    return self.slot ~= nil and controller.cores[self.slot] or nil
end


function ControllerPanel:pick(slot)
    self.slot, self.page = slot, "automaton"
    self.scroll, self.ordersFrom, self.teaching, self.hint = 0, 0, false, nil
end


local function isCore(stack)
    local item = stack and ITEM_REGISTRY[stack.item]
    return item ~= nil and item.automatonCore ~= nil
end


function ControllerPanel:isOpen(controller, slot)
    -- By this player's level, a joined computer's controller can lag behind
    return (self.screen.owner.level or 1) >= controller.slotLevel(slot)
end


function ControllerPanel:shiftIn(controller, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick): a core into the first empty slot, gear on the picked one
    if isCore(stack) then
        for i, core in ipairs(controller.cores) do
            if not core and self:isOpen(controller, i) then
                controller:putIn(i, stack.item)
                self:pick(i)
                return 1, true
            end
        end
        self.hint = "No empty slot"
        return 0, true
    end
    local core = self:picked(controller)
    if core == nil then
        return 0, false
    end
    for i, list in ipairs(ROWS) do
        for j, slot in ipairs(list) do
            if not core.equipment[slot.name] and core:canWear(slot.name, stack) then
                core.equipment[slot.name] = Items.copy(stack, 1)
                core:changed()
                return 1, true
            end
        end
    end
    -- Gear that doesnt fit stays in the bag instead of going on the player
    return 0, Equipments.slotFor(stack, core.equipment) ~= nil
end


function ControllerPanel:size()
    return W, H
end


function ControllerPanel:hoveredStack()
    return self.hovered
end


function ControllerPanel:wheel(dy)
    -- The lists scroll wherever the mouse is on the page, the orders when it is over them
    if self.page == "orders" and (self.sheet.mx or 0) < LIST_W + NEW_X - 10 then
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
function ControllerPanel.spellRows(spell, level, equipment)
    -- What the spell does when an automaton of that level with that gear casts it: a list of {name, value, bad}
    local stats, one = ENTITY_REGISTRY.Automaton.statsAt(level, equipment)
    one.combatStats = stats
    return SpellView.rows(spell, one, not ENTITY_REGISTRY.Automaton.fights(spell))
end


function ControllerPanel:spell(core, level, h)
    -- Its circle with what it does under it, or the spells to teach: the one under the mouse shows its circle
    local sheet = self.sheet
    local y = sheet:heading("Spell", SPELL_X, TOP, SPELL_W)
    local stageY = y
    local entry = core.spells[1]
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
            core:forget(1)
            self.teaching, self.scroll, self.hint = false, 0, nil
        end
        y = y + 34
    else
        sheet:text("Teach it one of your spells", SPELL_X, y, HINT_COLOR)
        y = y + Sheet.LINE + 4
    end
    if listed then
        shown = self:teachList(core, level, y, h) or shown
    else
        y = SpellView.runes(sheet, entry.spell, SPELL_X, y, SPELL_W)
        SpellView.stats(sheet, ControllerPanel.spellRows(entry.spell, level, core.equipment), SPELL_X, y, SPELL_W, h)
    end
    SpellView.circle(shown and shown.spell, SPELL_X, stageY, SPELL_W, STAGE_H)
end


function ControllerPanel:teachList(core, level, top, h)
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
        local ok, reason = core:canTeach(entry.spell, level)
        if sheet:over(SPELL_X, y, SPELL_W, TEACH_ROW) then
            over = entry
        end
        if sheet:button(sheet:fit(entry.name, SPELL_W - 24), SPELL_X, y, SPELL_W, TEACH_ROW - 3, {align = "left"}) then
            self.hint = reason
            if ok then
                core:teach(entry.name, entry.spell)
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
function ControllerPanel:gearPage(core, level, w, h)
    local sheet = self.sheet
    local y = sheet:heading("Gear", 0, TOP, 420)
    for i, list in ipairs(ROWS) do
        for j, slot in ipairs(list) do
            local before = core.equipment[slot.name]
            local after, reason, over = SlotWidget.update(sheet, before, 0, y, self.screen,
                function(stack) return stack.count == 1 and core:canWear(slot.name, stack) end)
            core.equipment[slot.name] = after or false
            if over then
                self.hovered = before or nil
            end
            if (after or false) ~= before then
                self.hint = nil
                core:changed()
            end
            self.hint = reason or self.hint
            local worn = core.equipment[slot.name]
            sheet:text(slot.label, CELL + 12, y + 2, HINT_COLOR)
            sheet:text(worn and sheet:fit(Items.stackName(worn), 350) or "Empty", CELL + 12, y + 22, not worn and HINT_COLOR or nil)
            y = y + GEAR_ROW
        end
    end
    sheet:wrapped("Shift+click gear in the bag to put it on, or in here to take it off", 0, y + 8, 420, HINT_COLOR)

    local x = 460
    local stats, one = ENTITY_REGISTRY.Automaton.statsAt(level, core.equipment)
    y = sheet:heading("With this gear", x, TOP, w - x)
    y = sheet:row("Health", string.format("%d", one.hpBar.maxHP), x, y, w - x)
    y = sheet:row("Defense", string.format("%d", stats.defense), x, y, w - x)
    y = sheet:row("Mana", string.format("%d", one.manaBar.maxMana), x, y, w - x)
    y = sheet:row("Spell damage", string.format("%d%%", stats.spellDamage * 100 + 0.5), x, y, w - x)
    y = sheet:row("Max complexity", string.format("%d", stats.maxComplexity), x, y, w - x)
    for i, bonus in ipairs(Sets.active(core.equipment)) do
        y = sheet:wrapped(string.format("%s set %d: %s", bonus.set.title, bonus.pieces, table.concat(bonus.effect.text, ", ")),
            x, y + 6, w - x, GOOD_COLOR)
    end
    local entry = core.spells[1]
    if entry ~= nil and entry.spell:getParams().complexity > stats.maxComplexity then
        sheet:wrapped(entry.name .. " is too complex for it with this gear", x, y + 10, w - x, BAD_COLOR)
    end
end


local function whereIs(core, block)
    -- "3 left, 2 up": where a chest is from the middle of its area
    local dx, dy = block.mx - core.mx, block.my - core.my
    local parts = {}
    if dx ~= 0 then
        table.insert(parts, math.abs(dx) .. (dx < 0 and " left" or " right"))
    end
    if dy ~= 0 then
        table.insert(parts, math.abs(dy) .. (dy > 0 and " up" or " down"))
    end
    return table.concat(parts, ", ")
end


local function chestLabel(core, chest, short)
    -- By the name a player gave it, with where it is unless short
    if chest.customName then
        return short and chest.customName or chest.customName .. "  (" .. whereIs(core, chest) .. ")"
    end
    return whereIs(core, chest)
end


local function inputsOf(make)
    local inputs = {}
    for i, input in ipairs(make.inputs) do
        inputs[i] = input.count .. " " .. Orders.inputName(input)
    end
    return table.concat(inputs, ", ")
end


local function automatonOf(core)
    local controller = core.controller
    for i, automaton in ipairs(map.automatons.list) do
        local at = automaton.coreAt     -- On a joined computer
        if automaton.core == core or (at ~= nil and at.x == controller.mx and at.y == controller.my and at.slot == core.index) then
            return automaton
        end
    end
    return nil
end


function ControllerPanel:chestChoice(core, current, any, x, y, w)
    -- Goes through the chests in the area with arrows, any first. Returns the picked one's map cell(false for any)
    local chests = self.places.chests
    local chest = current and Orders.chestAt(self.places, current)
    local at = 0
    for i, each in ipairs(chests) do
        if each == chest then
            at = i
        end
    end
    local step = self.sheet:pick(not current and any or chest and chestLabel(core, chest, true) or "Gone", x, y, w)
    if step ~= 0 then
        at = (at + step) % (#chests + 1)
        return at > 0 and {x = chests[at].mx, y = chests[at].my} or false
    end
    if chest and self.sheet:over(x, y, w, 24) and chest.customName then
        self.note = chest.customName .. ": " .. whereIs(core, chest)
    end
    return current
end


-- Its crafting orders
function ControllerPanel:ordersPage(core, w, h)
    self:look(core)
    local sheet = self.sheet
    local automaton = automatonOf(core)
    local states = automaton ~= nil and automaton.orderStates or {}
    local top = sheet:heading("Orders, the first one goes first", 0, TOP, ORDER_W)
    local remove, up = nil, nil
    self.ordersFrom = math.max(0, math.min(self.ordersFrom, #core.orders - ORDERS_SHOWN))
    sheet:scrollbar(self.ordersFrom * ORDER_H, #core.orders * ORDER_H, ORDER_W + 10, top, ORDERS_SHOWN * ORDER_H - 8)
    for i = self.ordersFrom + 1, math.min(#core.orders, self.ordersFrom + ORDERS_SHOWN) do
        local order = core.orders[i]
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
        order.from = self:chestChoice(core, order.from, "Any chest", 52, y, 194)
        sheet:text("To", 262, y + 2)
        order.to = self:chestChoice(core, order.to, "Any chest", 294, y, 194)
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
    if #core.orders == 0 then
        sheet:wrapped("It takes from chests, makes things at the stations in its area and puts them in a chest", 0, top, ORDER_W, HINT_COLOR)
    end
    if remove ~= nil then
        table.remove(core.orders, remove)
    elseif up ~= nil then
        core.orders[up], core.orders[up - 1] = core.orders[up - 1], core.orders[up]
    end
    self:addOrder(core, NEW_X, w - NEW_X, h)
end


function ControllerPanel:look(core)
    -- The chests and stations in the area, looked for now and then
    local now = love.timer.getTime()
    if self.places == nil or self.placesOf ~= core or now - self.lookedAt > LOOK_AGAIN then
        self.places, self.placesOf, self.lookedAt = Orders.places(core), core, now
    end
end


local function guardText(core)
    -- When it fights, it depends on what comes before it
    local rank = core:rank("guard")
    for i, job in ipairs(core.jobs) do
        if i < rank and core:does(job.kind) then
            return "Fights when there is nothing above to do, or when it is hurt"
        end
    end
    return "Fights whatever comes into its area"
end


function ControllerPanel:jobs(core, w, h)
    -- What it does, first to last: each can be moved up or turned off
    local sheet = self.sheet
    local automaton = automatonOf(core)
    local states = automaton ~= nil and automaton.jobStates or {}
    local locked, raise, shown = {}, nil, 0
    local y = sheet:heading("Jobs, the first one goes first", 0, TOP, w)
    for i, job in ipairs(core.jobs) do
        if core:can(job.kind) then
            shown = shown + 1
            if sheet:button("^", 0, y, 24, 24, {disabled = shown == 1}) then
                raise = job.kind
            end
            if sheet:check(JOBS[job.kind], job.on, 34, y + 2) then
                core:turn(job.kind, not job.on)
            end
            y = y + 28
            local state = states[job.kind]
            local text, color = "...", HINT_COLOR
            if not job.on then
                text = "Turned off"
            elseif job.kind == "guard" then
                text, color = guardText(core), GOOD_COLOR
            elseif type(state) == "table" and state.text ~= nil then
                text, color = tostring(state.text), KIND_COLORS[state.kind] or HINT_COLOR
            end
            y = sheet:wrapped(text, 34, y, w - 34, color)
            if job.kind == "harvest" and job.on then
                self:look(core)
                sheet:text("To", 34, y + 4)
                core.harvestTo = self:chestChoice(core, core.harvestTo, "Any chest", 64, y + 2, w - 64)
                y = y + 28
            end
            y = y + 8
        else
            table.insert(locked, JOBS[job.kind])
        end
    end
    if raise ~= nil then
        core:raise(raise)
    end
    if #locked > 0 then
        sheet:wrapped("The runes in its spell unlock more: Damage to guard, Harvest and Grow for crops and trees", 0, y + 4, w, HINT_COLOR)
    end
end


function ControllerPanel:addOrder(core, x, w, h)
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

    local full = #core.orders >= core.info.orders
    local viewH = h - y - Sheet.LINE * 3 - 8
    local makes = inCategory[self.category]
    self.scroll = math.max(0, math.min(self.scroll, math.ceil(#makes / COLUMNS) * CELL - viewH))
    local hovered = nil
    love.graphics.push("all")
    sheet:clip(x, y, w, viewH)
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
            table.insert(core.orders, Orders.new(hovered))
            self.ordersFrom = #core.orders     -- Down to the new one
        end
    else
        sheet:wrapped(full and "It remembers " .. core.info.orders .. " orders, take one away first" or "Click one to order it", x, y, w, HINT_COLOR)
    end
end


-- Its patrol
local function lostPoints(core)
    -- The points its automaton cant get to, as number -> true
    local automaton, lost = automatonOf(core), {}
    if automaton ~= nil then
        for i, index in ipairs(automaton.remote and (automaton.pointsLost or {}) or automaton:lostPoints()) do
            lost[index] = true
        end
    end
    return lost
end


function ControllerPanel:patrol(core, x, w, h)
    -- Where it walks when it has nothing to do, how far it goes, and what fills its mana
    local sheet = self.sheet
    local count = #core.points
    local y = sheet:heading("Patrol", x, TOP, w)
    y = sheet:wrapped(count == 0 and "Walks anywhere in its area" or count == 1 and "Stands at its post"
        or "Walks between " .. count .. " points", x, y, w)
    for i in pairs(lostPoints(core)) do
        if i <= count then
            y = sheet:wrapped("No way to point " .. i, x, y, w, BAD_COLOR)
        end
    end
    if sheet:button("Set patrol points", x, y + 4, w, 28, {disabled = self.screen.held ~= nil}) then
        self.marking, self.hint = "points", nil
    end
    y = sheet:heading("Area", x, y + 50, w)
    local step = sheet:pick(core.radius .. " of " .. core.info.range .. " tiles", x, y, w)
    if step ~= 0 then
        core:setRadius(core.radius + step * 2)
    end
    y = sheet:wrapped(core:atController() and "Around the controller" or "Its middle: " .. whereIs(core.controller, core)
        .. " of the controller", x, y + 32, w, HINT_COLOR)
    if sheet:button("Move its area", x, y + 4, w, 28, {disabled = self.screen.held ~= nil}) then
        self.marking, self.hint = "spot", nil
    end
    y = sheet:heading("Mana", x, y + 50, w)
    local free = core:isFree()
    y = sheet:row("Upkeep", free and "Free" or string.format("%g a second", AUTOMATON_UPKEEP), x, y, w)
    if core.controller:isResting(core.index) then
        sheet:wrapped("Called back: no mana for its upkeep", x, y, w, BAD_COLOR)
    elseif core:network() == nil and not free then
        sheet:wrapped("No node of your network is near its area's middle", x, y, w, HINT_COLOR)
    end
    if sheet:button("Take the core out", x, h - 28, w, 28) then
        self:takeOut(core)
    end
end


function ControllerPanel:takeOut(core)
    -- Into the bag, with nothing on it that would be lost
    if core:hasContents() then
        self.hint = "Take its gear off first"
    elseif Inventories.add(self.screen.owner.inventory, core.name, 1) > 0 then
        self.hint = "No room in your bag"
    else
        core.controller:takeOut(core.index)
    end
end


function ControllerPanel:mark(controller)
    -- Instead of the whole screen while its points are set or its spot is picked, so the world can be seen and clicked(under
    -- the health bars, out of the way). The controller stays open wherever its owner walks(see CharacterScreen:blockInReach),
    -- so a joined player's clicks reach the host like everything else its screen changes(see network/screenSync)
    local core = self:picked(controller)
    if core == nil then
        self:stopMarking()
        return
    end
    local points = self.marking == "points"
    local w, h = 420, 172
    Slab.BeginWindow("PatrolPoints", {
        Title = points and "Patrol points" or "Its area", X = 20, Y = 125, W = w, H = h,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        Slab.Textf(points and "Click where it should walk, in order. Click a point to take it away. One point is a post it stands at."
            or "Walk to where it should work and click the floor. It has to be near a battery, conduit or anything else of your network.",
            {W = w - TEXT_WRAP_MARGIN, Color = HINT_COLOR})
        Slab.Text(points and string.format("%d of %d points", #core.points, AUTOMATON_POINTS) or core.radius .. " tiles each way")
        if self.hint ~= nil then
            Slab.SameLine()
            Slab.Text("  " .. self.hint, {Color = BAD_COLOR})
        end
        if Slab.Button("Done", {W = 120}) then
            self:stopMarking()
        end
        if points then
            Slab.SameLine()
            if Slab.Button("Clear", {W = 120, Disabled = #core.points == 0}) and #core.points > 0 then
                core.points, self.hint = {}, nil
            end
        end
    Slab.EndWindow()
    if self.marking and Slab.IsVoidClicked(1) then
        local x, y = mouseToLove()
        local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
        local _, why = nil, nil
        if points then
            _, why = core:mark(tx, ty)
        else
            _, why = core:pickSpot(tx, ty)
        end
        self.hint = why
    end
end


function ControllerPanel:stopMarking()
    self.marking, self.hint = false, nil
end


function ControllerPanel:drawWorld(controller)
    local core = self:picked(controller)
    if core == nil then
        return
    end
    -- Its points in the world while its screen is open, numbered and joined in the order it walks them, and its area
    -- with its middle while that or they are set
    local lost, places = lostPoints(core), {}
    love.graphics.push("all")
    love.graphics.setLineWidth(2)
    for i, point in ipairs(core.points) do
        local tx, ty = core:pointTile(point)
        places[i] = {x = (tx + 0.5) * TILE_SIZE, y = (ty + 0.5) * TILE_SIZE}
    end
    love.graphics.setColor(AUTOMATON_COLOR[1], AUTOMATON_COLOR[2], AUTOMATON_COLOR[3], 0.35)
    if self.marking then
        local area = core:area()
        love.graphics.rectangle("line", area[1] * TILE_SIZE, area[2] * TILE_SIZE,
            (area[3] - area[1] + 1) * TILE_SIZE, (area[4] - area[2] + 1) * TILE_SIZE)
        local x, y = core.x + core.width / 2, core.y + core.height / 2
        love.graphics.circle("fill", x, y, POINT_SIZE)
        love.graphics.circle("line", x, y, POINT_SIZE * 1.6)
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
        love.graphics.setColor(lost[i] and BAD_COLOR or AUTOMATON_COLOR)
        love.graphics.circle("line", place.x, place.y, POINT_SIZE)
        PixelFont.print(tostring(i), place.x + 1, place.y - PixelFont.capHeight(1) / 2, 1, "center")
    end
    love.graphics.pop()
end


-- Its network and slots
function ControllerPanel:network(controller, w)
    -- What the network holds, and what went in and out in the last second
    local sheet = self.sheet
    local total, most = ManaNetwork.stored(controller)
    if controller.netRoom > most then       -- A joined computer that doesnt see the far ones
        total, most = controller.netStored, controller.netRoom
    end
    sheet:text("Mana", 0, 4, TITLE_COLOR)
    sheet:bar(most > 0 and total / most or 0, 56, 6, 330, 18, Theme.COLORS.magic)
    local x = 400
    x = x + sheet:text(string.format("%d / %d", math.floor(total), most), x, 4) + 28
    x = x + sheet:text(string.format("+%.1f", controller.gainRate), x, 4, controller.gainRate > 0 and GOOD_COLOR or HINT_COLOR) + 12
    x = x + sheet:text(string.format("-%.1f", controller.spendRate), x, 4, controller.spendRate > 0 and BAD_COLOR or HINT_COLOR) + 12
    sheet:text("a second", x, 4, HINT_COLOR)
    if sheet:check("Feed the player", controller.feedPlayer, w - 170, 5) then
        controller.feedPlayer = not controller.feedPlayer
    end
end


local function stateOf(controller, core)
    -- What its automaton is up to, in a few words
    if controller:isResting(core.index) then
        return "Needs mana", BAD_COLOR
    end
    local automaton = automatonOf(core)
    if automaton == nil then
        return core:atController() and "Coming" or "Away", HINT_COLOR
    elseif automaton.stuck then
        return "Cant do its orders", BAD_COLOR
    end
    return "At work", GOOD_COLOR
end


function ControllerPanel:slots(controller)
    -- A click picks a slot, and puts a held core in it when it is empty
    local sheet = self.sheet
    local y, w = sheet:heading("Automatons", 0, TOP_H, LIST_W - 22), LIST_W - 22
    for i, core in ipairs(controller.cores) do
        local open = self:isOpen(controller, i)
        local over = sheet:over(0, y, w, SLOT_H - 6)
        if self.slot == i then
            local c = Theme.COLORS.edge
            love.graphics.setColor(c[1], c[2], c[3], 0.35)
            love.graphics.rectangle("fill", 0, y, w, SLOT_H - 6, 4)
        end
        love.graphics.setColor(1, 1, 1, open and 1 or 0.4)
        SlotWidget.paint(core and {item = core.name, count = 1} or false, 4, y + 10, over and open)
        local tx, tw = CELL + 14, w - CELL - 16
        if core then
            local text, color = stateOf(controller, core)
            local entry = core.spells[1]
            sheet:text(sheet:fit(Items.displayName(core.name):gsub(" Automaton Core", ""), tw), tx, y + 2, TITLE_COLOR)
            sheet:text(sheet:fit(entry and entry.name or "No spell", tw), tx, y + 23, not entry and HINT_COLOR or nil)
            sheet:text(sheet:fit(text, tw), tx, y + 44, color)
        else
            sheet:text(open and "Empty" or "At level " .. controller.slotLevel(i), tx, y + 23, HINT_COLOR)
        end
        if over and Slab.IsMouseClicked(1) and open then
            local held = self.screen.held
            if not core and isCore(held) then
                controller:putIn(i, held.item)
                held.count = held.count - 1
                self.screen.held = held.count > 0 and held or nil
            end
            self:pick(i)
        end
        y = y + SLOT_H
    end
    -- Its Remote Nodes
    if controller.remotesOn + controller.remotesOff > 0 then
        y = sheet:heading("Far places", 0, y + 4, w)
        if controller.remotesOn > 0 then
            sheet:text(string.format("%d joined, -%.1f", controller.remotesOn, controller.remotesTake), 0, y)
            y = y + 20
        end
        if controller.remotesOff > 0 then
            sheet:text(controller.remotesOff .. " off: no mana", 0, y, BAD_COLOR)
        end
    end
end


function ControllerPanel:emptyPage(w)
    local y = self.sheet:heading("Your mana network", 0, 0, w)
    y = self.sheet:wrapped("Batteries, conduits and powered stations near each other work once they are joined to this controller. You can have one.",
        0, y, w)
    y = self.sheet:heading("Automatons", 0, y + 16, w)
    y = self.sheet:wrapped("Put an Automaton Core in a slot: click the slot with it, or Shift+click it in your bag. Its automaton comes at once.",
        0, y, w)
    self.sheet:wrapped(string.format("The first needs no mana, every other one takes %g a second. More slots open as your level goes up.",
        AUTOMATON_UPKEEP), 0, y + 6, w, HINT_COLOR)
    if self.hint ~= nil then
        self.sheet:text(self.hint, 0, y + 70, BAD_COLOR)
    end
end


function ControllerPanel:update(x, y, windowW, windowH, controller)
    if self.slot == nil then
        local first = controller:firstCore()
        self.slot = first ~= nil and first.index or nil
    end
    Slab.BeginWindow("ManaController", {
        Title = "Mana Controller", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        self.hovered, self.note = nil, nil
        sheet:begin(w, h)
        self:network(controller, w)
        self:slots(controller)
        sheet:shift(LIST_W, TOP_H)
        local core = self:picked(controller)
        if core ~= nil then
            self:corePage(core, w - LIST_W, h - TOP_H)
        else
            self:emptyPage(w - LIST_W)
        end
        sheet:shift(0, 0)
        sheet:finish()
    Slab.EndWindow()
end


function ControllerPanel:corePage(core, w, h)
    local sheet = self.sheet
    local level = core.levelFor(self.screen.owner)
    for i, page in ipairs(PAGES) do
        if sheet:button(page[2], (i - 1) * 138, 0, 130, 28, {selected = self.page == page[1]}) then
            self.page, self.scroll, self.teaching, self.hint = page[1], 0, false, nil
        end
    end
    local page = self.page
    if page == "orders" then
        self:ordersPage(core, w, h)
    elseif page == "gear" then
        self:gearPage(core, level, w, h)
    else
        self:jobs(core, SPELL_X - 20, h)
        self:spell(core, level, h)
        self:patrol(core, PATROL_X, w - PATROL_X, h)
    end
    if self.hint ~= nil or self.note ~= nil then
        sheet:text(sheet:fit(self.hint or self.note, w - 430), 424, 4, self.hint and BAD_COLOR or HINT_COLOR, "right", w - 424)
    else
        sheet:text("Level " .. level .. " automaton", 424, 4, HINT_COLOR, "right", w - 424)
    end
end

return ControllerPanel
