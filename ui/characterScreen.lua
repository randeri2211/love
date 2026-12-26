local Slab = require "libraries.Slab"
local Humanoid = require "animations.humanoid"
local Items = require "items.items"
local Inventories = require "items.inventories"
local Equipments = require "items.equipments"
local CraftingPanel = require "ui.craftingPanel"
local Crafting = require "items.crafting"
local Elements = require "magic.elements"
local ItemTooltip = require "ui.itemTooltip"
local Sheet = require "ui.sheet"
local Levels = require "components.stats.levels"
local Sets = require "items.sets"
local Theme = require "ui.theme"

-- Character screen: the bag(the inventory grid) at the left under the health bars, and one window in the middle of the
-- screen or none(see show): the character with its gear and stats, crafting, or the open block's panel(a chest, an arcane
-- table), which stays while the block is in reach
-- Items move with a stack held in the hand: left click picks up, places, merges or swaps a whole stack,
-- right click picks up half a stack or places one item, clicking outside the window throws the held stack
-- Shift+click sends a stack across(see shiftClick): between the inventory and an open chest or station, else onto the
-- character(gear) or between the hotbar and the rest, and worn gear back to the inventory. Ctrl+click locks an
-- inventory slot(locked slots and the hotbar stay put when storing to chests)
local CharacterScreen = {}

-- Layout
local COLUMNS = 10
local CELL = 46             -- Pixels per inventory slot
local ICON = 32
local PANEL_W, PANEL_H = 300, 972       -- A block's panel without a size of its own
local MARGIN = 16
local BAG_X = 20
local BAG_Y = 150                       -- Until the bars have been drawn once(see Hud.bottom)
local INVENTORY_EXTRA_H = 100           -- Bag window height over the grid: title, the buttons and the hint lines
-- The Character window
local CHARACTER_W, CHARACTER_H = 880, 500
local PREVIEW_W, PREVIEW_H = 276, 186
local PREVIEW_SCALE = 2.6               -- The character preview drawn bigger than in the world
local STATS_X, STATS_W = 306, 240       -- Its middle column
local COMBAT_X = 576                    -- And its right one

-- The equipment slots under the character: the armor and the hands on the first row(a focus, tome or shield goes in the
-- off hand), the trinkets under them
-- Every slot keeps where it is drawn(col and row, from 0)
local EQUIP_SLOTS = {}
for i, slot in ipairs(ARMOR_SLOTS) do
    table.insert(EQUIP_SLOTS, {name = slot.name, label = slot.label, col = i - 1, row = 0})
end
for i, slot in ipairs(HAND_SLOTS) do
    table.insert(EQUIP_SLOTS, {name = slot.name, label = slot.label, col = #ARMOR_SLOTS + i - 1, row = 0})
end
for i, slot in ipairs(ACCESSORY_SLOTS) do
    table.insert(EQUIP_SLOTS, {name = slot.name, label = slot.label, col = i - 1, row = 1})
end

-- Colors
local HOVER_EDGE = Theme.COLORS.slotHover
local STAGE_COLOR = Theme.COLORS.slot
local HINT_COLOR = Theme.COLORS.textDim
local HOTBAR_SLOT_COLOR = Theme.COLORS.hotbarSlot    -- The first row is the hotbar
local SELECTED_EDGE = Theme.COLORS.slotSelected            -- The selected hotbar slot
local BONUS_COLOR = Theme.COLORS.good               -- Stats added by armor
local EMPTY_LABEL_COLOR = Theme.COLORS.label
local LOCK_COLOR = Theme.COLORS.slotSelected               -- The lock on a locked slot
local GOOD_COLOR = Theme.COLORS.good


function CharacterScreen:new(owner, block)
    -- Only the bag, or with the panel of an open block
    local screen = {}
    setmetatable(screen, self)
    self.__index = self

    screen.owner = owner            -- The player whose stats and inventory it shows
    screen.held = nil               -- Stack in the hand, {item, count}
    screen.hovered = nil            -- Slot index under the mouse
    screen.crafting = CraftingPanel:new(owner)
    screen.block = block            -- Open block with slots, nil for none
    screen.middle = nil             -- "character" or "crafting" when that window is open(see show)
    screen.sheet = Sheet:new("CharacterPage")
    screen.panels = {}              -- The block panels made so far, by module(see blockPanel)
    screen.message = nil            -- What Quick stack did
    -- Its own copy of the body for the preview, standing still and facing right
    screen.preview = Humanoid.build(owner.width, owner.height, PLAYER_SKIN)
    Humanoid.face(screen.preview, "right")
    Humanoid.holdSetup(screen.preview)     -- Holds what the character holds(see characterWindow)
    return screen
end


local drawStack     -- Defined with the grid drawing below


local function windowOptions(title, x, y, w, h)
    return {
        Title = title,
        X = x, Y = y, W = w, H = h,
        AllowMove = false,
        AllowResize = false,
        AutoSizeWindow = false,
        ShowMinimize = false,
        NoSavedSettings = true,
    }
end


function CharacterScreen:show(middle)
    -- Opens "character" or "crafting" in the middle, nil for nothing there. An open block closes, there is one window
    self.middle, self.block = middle, nil
    self.hoveredEquip, self.equipHint, self.crafting.hovered = nil, nil, nil
end


function CharacterScreen:toggle(middle)
    self:show(self.middle ~= middle and middle or nil)
end


function CharacterScreen:openBlock(block)
    self:show(nil)
    self.block = block
end


function CharacterScreen:update()
    -- Slab windows, called every frame while the screen is open
    local w, h = love.graphics.getDimensions()
    local rows = math.ceil(self.owner.inventory.size / COLUMNS)
    local gridW, gridH = COLUMNS * CELL, rows * CELL

    -- The open block closes when it is gone or out of reach
    if self.block ~= nil and not self:blockInReach() then
        self.block = nil
    end
    local panel = self:blockPanel()
    if self:marking() then
        self.hoveredEquip, self.hovered = nil, nil
        panel:mark(self.block)
        return
    end

    local bagY = (uihandler.hud and uihandler.hud.bottom or BAG_Y) + MARGIN
    self:inventoryWindow(BAG_X, bagY, gridW, gridH)

    -- The window in the middle of the screen, or as close to it as the bag leaves room for
    local function place(windowW, windowH)
        local x = math.max(BAG_X + gridW + 20 + MARGIN, math.floor((w - windowW) / 2))
        return x, math.max(MARGIN, math.floor((h - windowH) / 2) - 40)     -- A little above, clear of the hotbar
    end
    if panel ~= nil then
        -- A panel can be a size of its own(an open chest is as wide as its grid)
        local panelW, panelH = PANEL_W, PANEL_H
        if panel.size ~= nil then
            panelW, panelH = panel:size(self.block, {w = gridW, cell = CELL, columns = COLUMNS})
        end
        local x, y = place(panelW, panelH)
        panel:update(x, y, panelW, panelH, self.block)
    elseif self.middle == "character" then
        self:characterWindow(place(CHARACTER_W, CHARACTER_H))
    elseif self.middle == "crafting" then
        local x, y = place(CraftingPanel.W, CraftingPanel.H)
        self.crafting:update(x, y, self.held ~= nil)
    end

    -- A click on no window throws the held stack into the world
    if self.held ~= nil and Slab.IsVoidClicked(1) then
        self:throwHeld()
    end
end


function CharacterScreen:blockPanel()
    -- The panel of the open block, nil when none is open or it has no panel
    -- A block names its panel's module(block.panel = "ui.chestPanel"), shown in the middle of the
    -- screen. A panel is made with Panel:new(screen) and drawn with panel:update(x, y, w, h, block); it can
    -- also have size(block, grid) for a size of its own(else PANEL_W x PANEL_H, grid = {w, cell, columns} of the
    -- inventory) and hoveredStack(block) for its tooltip, wheel(dy) to scroll, drawWorld(block) to show things in the world, and while
    -- panel.marking is set mark(block) is called instead of the whole screen and clicks in the world are its own
    local block = self.block
    if block == nil or block.panel == nil then
        return nil
    end
    if self.panels[block.panel] == nil then
        self.panels[block.panel] = require(block.panel):new(self)
    end
    return self.panels[block.panel]
end


function CharacterScreen:typing()
    -- True while the open block's panel has a text box open(a chest's name)
    local panel = self:blockPanel()
    return panel ~= nil and panel.typing ~= nil and panel:typing(self.block)
end


function CharacterScreen:marking()
    -- True while the open block's panel takes clicks in the world(an automaton's patrol points), its windows are away then
    local panel = self:blockPanel()
    return panel ~= nil and panel.marking ~= nil and panel.marking ~= false
end


function CharacterScreen:drawWorld()
    -- What the open block's panel shows in the world, under the camera
    local panel = self:blockPanel()
    if panel ~= nil and panel.drawWorld ~= nil then
        panel:drawWorld(self.block)
    end
end


function CharacterScreen:blockInReach()
    -- True while the open block is still in the map and within interaction distance(a little more, so it doesnt flicker)
    -- While a place in the world is picked(an automaton's spot) its owner can walk there with a block of theirs that allows it
    local block = self.block
    if map:get(block.mx, block.my) ~= block then
        return false
    end
    if self:marking() and block.runsAnywhere then
        return true
    end
    local px, py = self.owner:mapCenter()
    return distance(px, py + 1, block.mx, block.my) <= INTERACT_DISTANCE + 1
end


function CharacterScreen:wheel(dy)
    -- Mouse wheel while the screen is open, the crafting grid scrolls under it, or a list of the open block's panel
    local panel = self:blockPanel()
    if panel ~= nil then
        return panel.wheel ~= nil and panel:wheel(dy)
    end
    return self.middle == "crafting" and self.crafting:wheel(dy)
end


-- Character
function CharacterScreen:characterWindow(x, y)
    -- Three columns: the character with its gear, the level with the stats, and what they add up to
    local sheet = self.sheet
    Slab.BeginWindow("CharacterStats", windowOptions("Character", x, y, CHARACTER_W, CHARACTER_H))
        local w, h = Sheet.inner(CHARACTER_W, CHARACTER_H)
        self:drawPreview()
        sheet:begin(w, h)
        self:drawGear(sheet, h)
        self:drawStats(sheet, STATS_X, STATS_W)
        self:drawCombat(sheet, COMBAT_X, w - COMBAT_X)
        sheet:finish()
    Slab.EndWindow()
end


function CharacterScreen:drawPreview()
    -- The character holding what it wears, drawn into its own canvas
    local owner = self.owner
    if self.previewCanvas == nil then
        self.previewCanvas = love.graphics.newCanvas(PREVIEW_W - 4, PREVIEW_H - 4)
    end
    love.graphics.push("all")
    love.graphics.setCanvas(self.previewCanvas)
    love.graphics.origin()
    love.graphics.clear(STAGE_COLOR)
    love.graphics.translate(PREVIEW_W / 2 - 2, PREVIEW_H / 2 - 2)
    love.graphics.scale(PREVIEW_SCALE)
    Humanoid.place(self.preview, 0, 0, owner.height)
    Humanoid.showEquipment(self.preview, owner.equipment or {}, HELD_POSES.walk)
    self.preview.actor:Update(0)
    Humanoid.updateHeld(self.preview, love.timer.getTime())     -- After the update, a focus still bobs
    self.preview.actor:Draw()
    love.graphics.pop()
end


function CharacterScreen:drawGear(sheet, h)
    local owner = self.owner
    Theme.slot(0, 0, PREVIEW_W, PREVIEW_H)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.previewCanvas, 2, 2)

    -- Armor and hand slots under the character
    local top = PREVIEW_H + 8
    self:handleEquipmentMouse(sheet, 0, top)
    self:drawEquipment(sheet, 0, top)
    local y = top + CELL * 2 + 8
    local stack = self.hoveredEquip and owner.equipment[self.hoveredEquip]
    if self.equipHint ~= nil then
        y = sheet:wrapped(self.equipHint, 0, y, PREVIEW_W, HINT_COLOR)
    elseif stack then
        y = sheet:wrapped(Items.stackName(stack), 0, y, PREVIEW_W)
    else
        y = sheet:wrapped("Click a slot to swap gear", 0, y, PREVIEW_W, HINT_COLOR)
    end
    -- Set bonuses turned on by the armor worn
    for i, bonus in ipairs(Sets.active(owner.equipment)) do
        y = sheet:wrapped(string.format("%s set %d: %s", bonus.set.title, bonus.pieces, table.concat(bonus.effect.text, ", ")),
            0, y + 4, PREVIEW_W, BONUS_COLOR)
    end
end


function CharacterScreen:drawStats(sheet, x, w)
    local owner = self.owner
    local y = sheet:heading(owner.name or "Player", x, 0, w)
    y = sheet:row("Health", string.format("%d / %d", math.floor(owner.hpBar.currentHP + 0.5), math.floor(owner.hpBar.maxHP + 0.5)), x, y, w)
    y = sheet:row("Mana", string.format("%d / %d", math.floor(owner.manaBar.currentMana + 0.5), math.floor(owner.manaBar.maxMana + 0.5)), x, y, w)
    if owner.level ~= nil then
        local next = Levels.xpToNext(owner.level)
        y = sheet:heading("Level " .. owner.level, x, y + 14, w)
        sheet:bar(owner.xp / next, x, y, w, 14, LEVEL_COLOR)
        y = sheet:row("Experience", string.format("%d / %d", math.floor(owner.xp), next), x, y + 18, w)
    end

    -- The stats with what the gear adds, and a + for each while there are points to spend
    local points = owner.statPoints or 0
    y = sheet:heading("Stats", x, y + 14, w)
    if points > 0 then
        sheet:text(string.format("%d to spend", points), x, y - Sheet.HEADING_H, GOOD_COLOR, "right", w)
    end
    local bonus = owner.combatStats and owner.combatStats.statBonus or {}
    for i, stat in ipairs(Levels.STATS) do
        local extra = bonus[stat] or 0
        local left = x
        if points > 0 then
            if sheet:button("+", x, y, 24, 22) then
                Levels.spend(owner, stat)
            end
            left = x + 34
        end
        sheet:text(stat:sub(1, 1):upper() .. stat:sub(2), left, y + 1)
        local value = tostring(owner.stats[stat] + extra)
        sheet:text(value, x, y + 1, Theme.COLORS.gold, "right", w)
        if extra ~= 0 then
            sheet:text(string.format("(%+d)", extra), x, y + 1, extra > 0 and BONUS_COLOR or Theme.COLORS.bad, "right", w - sheet.font:getWidth(value) - 8)
        end
        y = y + 27
    end
end


function CharacterScreen:drawCombat(sheet, x, w)
    -- What the stats and the gear add up to
    local owner = self.owner
    local combat = owner.combatStats
    local y = sheet:heading("Combat", x, 0, w)
    local function percent(part)
        return math.floor(part * 100 + 0.5) .. "%"
    end
    if combat ~= nil then
        -- Spell values as one change each, the same multipliers spells use(see Spell.multipliers)
        local function change(multiplier)
            return string.format("%+d%%", math.floor((multiplier - 1) * 100 + 0.5))
        end
        y = sheet:row("Spell damage", change(combat.spellDamage), x, y, w)
        y = sheet:row("Spell cooldown", change(combat.spellCooldown), x, y, w)
        y = sheet:row("Cast speed", change(combat.castSpeed), x, y, w)
        y = sheet:row("Mana cost", change(combat.spellManaCost), x, y, w)
        y = sheet:row("Max complexity", combat.maxComplexity, x, y, w)
        y = sheet:row("Crit chance", percent(combat.critChance), x, y, w)
        y = sheet:row("Crit damage", percent(combat.critMultiplier), x, y, w)
        y = sheet:row("Defense", string.format("%d (-%s)", math.floor(combat.defense + 0.5), percent(combat.damageReduction)), x, y, w)
        y = sheet:row("Dig cap", combat.digCap, x, y, w)
    end
    y = sheet:row("Health regen", string.format("%.1f/s", owner.hpBar.regen), x, y, w)
    y = sheet:row("Mana regen", string.format("%.1f/s", owner.manaBar.manaRegen), x, y, w)
    local jumpTiles = owner.movement.jumpHeight ^ 2 / (2 * GRAVITY * JUMP_GRAVITY_SCALE * owner:gravityScale()) / TILE_SIZE
    y = sheet:row("Speed", string.format("%.1f tiles/s", owner.movement.maxSpeed / TILE_SIZE), x, y, w)
    y = sheet:row("Jump", string.format("%.1f tiles", jumpTiles), x, y, w)
    if combat ~= nil then
        -- The part of each element they block, every element there is(see magic/elements)
        y = sheet:heading("Resists", x, y + 12, w)
        for i, element in ipairs(Elements.LIST) do
            y = sheet:row(element.name, percent(combat.resistReduction[element.name]), x, y, w)
        end
    end
end


-- Equipment
function CharacterScreen:handleEquipmentMouse(sheet, ox, oy)
    -- Equipment slot under the mouse, a click swaps it with the held stack when the held item goes in that slot
    self.hoveredEquip = nil
    local slot = nil
    for i, s in ipairs(EQUIP_SLOTS) do
        if sheet:over(ox + s.col * CELL, oy + s.row * CELL, CELL, CELL) then
            slot = s
        end
    end
    if slot == nil then
        return
    end
    self.hoveredEquip = slot.name
    local worn = self.owner.equipment[slot.name]
    if Slab.IsMouseClicked(1) and self.held == nil and worn and love.keyboard.isDown("lshift", "rshift") then
        -- Shift+click takes it off into the inventory, when there is room
        if Inventories.addStack(self.owner.inventory, worn) == 0 then
            self.owner.equipment[slot.name] = false
            self.owner.statsDirty = true
        else
            self.equipHint = "No room in the inventory"
        end
    elseif Slab.IsMouseClicked(1) or Slab.IsMouseClicked(2) then
        self:equipClick(slot)
    end
end


function CharacterScreen:equipClick(slot)
    local equipment = self.owner.equipment
    local worn, held = equipment[slot.name], self.held
    self.equipHint = nil
    if held == nil then
        if worn then
            self.held, equipment[slot.name] = worn, false
            self.owner.statsDirty = true
        end
    else
        local fits, reason = Equipments.fits(slot.name, held, equipment)
        if fits then
            -- Armor and tools are one piece, a held stack of them can only be one
            equipment[slot.name], self.held = held, worn or nil
            self.owner.statsDirty = true
        else
            self.equipHint = reason or ("Only " .. slot.label:lower() .. " armor goes there")
        end
    end
end


function CharacterScreen:drawEquipment(sheet, ox, oy)
    local font = sheet.font
    for i, slot in ipairs(EQUIP_SLOTS) do
        local x, y = ox + slot.col * CELL, oy + slot.row * CELL
        local hovered = slot.name == self.hoveredEquip
        Theme.slot(x + 2, y + 2, CELL - 4, CELL - 4, hovered and HOVER_EDGE or nil)
        local worn = self.owner.equipment[slot.name]
        if worn then
            drawStack(worn, x, y)
        else
            -- Empty slots say what goes in them
            love.graphics.setColor(EMPTY_LABEL_COLOR)
            local label = slot.label
            -- Half size when it doesnt fit, the pixel font stays sharp at whole and half sizes
            local scale = font:getWidth(label) <= CELL - 8 and 1 or 0.5
            love.graphics.print(label, x + CELL / 2 - font:getWidth(label) * scale / 2, y + CELL / 2 - font:getHeight() * scale / 2, 0, scale, scale)
        end
    end
end


-- Inventory
function CharacterScreen:inventoryWindow(x, y, gridW, gridH)
    Slab.BeginWindow("CharacterInventory", windowOptions("Inventory", x, y, gridW + 20, gridH + INVENTORY_EXTRA_H))
        local inventory = self.owner.inventory
        local ox, oy = Slab.GetCursorPos({Absolute = true})
        self.gridX, self.gridY = ox, oy     -- Where the grid is on screen
        self.hovered = self:handleSlots(inventory, ox, oy, gridW, gridH)
        Slab.Image("InventoryGrid", {Image = self:drawSlots("gridCanvas", inventory, gridW, gridH, self.hovered, true)})

        -- The windows that open in the middle(also on their keys), and storing: every unlocked item outside the hotbar goes
        -- to a chest in reach that already has that item
        local third = math.floor((gridW - 8) / 3)
        local points = self.owner.statPoints or 0
        if Slab.Button(points > 0 and "Character +" .. points or "Character", {W = third, Color = self.middle == "character" and Theme.COLORS.selected or nil}) then
            self:toggle("character")
        end
        Slab.SameLine()
        if Slab.Button("Crafting", {W = third, Color = self.middle == "crafting" and Theme.COLORS.selected or nil}) then
            self:toggle("crafting")
        end
        Slab.SameLine()
        if Slab.Button("Quick stack", {W = third}) then
            self:quickStack()
        end

        -- Name of what is under the mouse, or how to use the grid
        local slot = self.hovered and inventory.slots[self.hovered]
        if self.hovered then
            self.message = nil
        end
        if slot then
            Slab.Text(string.format("%s  x%d", Items.stackName(slot), slot.count))
            Slab.Text(inventory.locked[self.hovered] and "Locked, Ctrl+click to unlock" or "Ctrl+click: lock the slot", {Color = HINT_COLOR})
        elseif self.held ~= nil then
            Slab.Text("Click outside to throw it", {Color = HINT_COLOR})
        elseif self.message ~= nil then
            Slab.Text(self.message, {Color = GOOD_COLOR})
        else
            Slab.Text("Left click: take or place a stack", {Color = HINT_COLOR})
            Slab.Text("Right click: take half or place one", {Color = HINT_COLOR})
        end
    Slab.EndWindow()
end


function CharacterScreen:storeSkip()
    -- The slots storing to a chest leaves alone: the hotbar and the locked ones
    local locked = self.owner.inventory.locked
    return function(index)
        return index <= HOTBAR_SIZE or locked[index] == true
    end
end


function CharacterScreen:quickStack()
    -- Store matching into every chest within reach, nearest first
    local moved, chests = 0, Crafting.nearbyChests(self.owner)
    for i, chest in ipairs(chests) do
        moved = moved + Inventories.storeAll(self.owner.inventory, chest.inventory, true, self:storeSkip())
    end
    if #chests == 0 then
        self.message = "No chest in reach"
    else
        self.message = moved > 0 and string.format("Stored %d stack%s", moved, moved > 1 and "s" or "") or "Nothing matches"
    end
end


function CharacterScreen:handleSlots(inventory, ox, oy, gridW, gridH)
    -- Slot of an inventory grid(the player one or a chest) under the mouse and what a click on it does, returns its index
    local mx, my = Slab.GetMousePosition()
    if mx < ox or my < oy or mx >= ox + gridW or my >= oy + gridH then
        return nil
    end
    local index = math.floor((my - oy) / CELL) * COLUMNS + math.floor((mx - ox) / CELL) + 1
    if index > inventory.size then
        return nil
    end
    if Slab.IsMouseClicked(1) then
        local chest = self.block ~= nil and self.block.inventory or nil
        if love.keyboard.isDown("lctrl", "rctrl") and inventory == self.owner.inventory then
            -- Locks or unlocks the slot
            inventory.locked[index] = not inventory.locked[index] or nil
        elseif love.keyboard.isDown("lshift", "rshift") and self.held == nil then
            self:shiftClick(inventory, index)
        else
            self:leftClick(inventory, index)
        end
    elseif Slab.IsMouseClicked(2) then
        self:rightClick(inventory, index)
    end
    return index
end


function CharacterScreen:shiftClick(inventory, index)
    -- Sends a slot's stack where it most likely goes, the first of: an open chest(or back from it), an open station's
    -- slots(its panel's shiftIn(block, stack), which takes what it can and returns how many, and true when it answered
    -- for the stack even though nothing moved), the character(gear, see Equipments.slotFor), the other part of the
    -- inventory(the hotbar to the rest, the rest to the hotbar)
    local slot = inventory.slots[index]
    if not slot then
        return
    end
    local own = self.owner.inventory
    local chest = self.block ~= nil and self.block.inventory or nil
    if chest ~= nil then
        Inventories.moveSlot(inventory, index, inventory == chest and own or chest)
        return
    end
    local panel = self:blockPanel()
    if panel ~= nil and panel.shiftIn ~= nil then
        local moved, handled = panel:shiftIn(self.block, slot)
        if moved > 0 then
            slot.count = slot.count - moved
            inventory.slots[index] = slot.count > 0 and slot or false
            return
        elseif handled then
            return
        end
    end
    local equipment = self.owner.equipment
    local gear = Equipments.slotFor(slot, equipment)
    if gear ~= nil then
        -- Gear is one piece: it goes on, what was worn there takes its place in the inventory
        local worn = equipment[gear]
        equipment[gear] = Items.copy(slot, 1)
        slot.count = slot.count - 1
        inventory.slots[index] = slot.count > 0 and slot or false
        if worn and not inventory.slots[index] then
            inventory.slots[index] = worn       -- A swap, in the slot it came from
        elseif worn and Inventories.addStack(own, worn) > 0 then
            map.drops:spawn(worn.item, 1, self.owner.x, self.owner.y, true, nil, worn.data)
        end
        self.owner.statsDirty = true
        return
    end
    if index <= HOTBAR_SIZE then
        Inventories.moveSlot(inventory, index, inventory, HOTBAR_SIZE + 1, inventory.size)
    else
        Inventories.moveSlot(inventory, index, inventory, 1, HOTBAR_SIZE)
    end
end


function CharacterScreen:leftClick(inventory, index)
    -- Pick up, place, merge or swap a whole stack
    self.equipHint = nil
    local slots = inventory.slots
    local slot, held = slots[index], self.held
    if held == nil then
        if slot then
            self.held, slots[index] = slot, false
        end
    elseif not slot then
        slots[index], self.held = held, nil
    elseif slot.item == held.item and not slot.data and not held.data then
        -- Items with data(wands) never merge, they swap like different items
        local moved = math.min(held.count, Items.maxStack(slot.item) - slot.count)
        slot.count = slot.count + moved
        held.count = held.count - moved
        if held.count <= 0 then
            self.held = nil
        end
    else
        slots[index], self.held = held, slot
    end
end


function CharacterScreen:rightClick(inventory, index)
    -- Empty hand picks up half the stack, a full hand places one item
    self.equipHint = nil
    local slots = inventory.slots
    local slot, held = slots[index], self.held
    if held == nil then
        if slot then
            local half = math.ceil(slot.count / 2)
            self.held = Items.copy(slot, half)
            slot.count = slot.count - half
            if slot.count <= 0 then
                slots[index] = false
            end
        end
    elseif not slot then
        slots[index] = Items.copy(held, 1)
        held.count = held.count - 1
    elseif slot.item == held.item and not slot.data and slot.count < Items.maxStack(slot.item) then
        slot.count = slot.count + 1
        held.count = held.count - 1
    end
    if self.held ~= nil and self.held.count <= 0 then
        self.held = nil
    end
end


function drawStack(stack, x, y)
    -- An item icon centered in a slot sized square at x, y with its count in the corner
    local pad = (CELL - ICON) / 2
    love.graphics.setColor(1, 1, 1, 1)
    Items.drawIcon(stack.item, x + pad, y + pad, ICON, stack)
    if stack.count > 1 then
        local text = tostring(stack.count)
        local font = love.graphics.getFont()
        local tx, ty = x + CELL - font:getWidth(text) - 4, y + CELL - font:getHeight() - 2
        love.graphics.setColor(0, 0, 0, 0.8)
        love.graphics.print(text, tx + 1, ty + 1)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(text, tx, ty)
    end
end


local function drawLock(x, y)
    -- A small padlock in the top left corner of a slot
    love.graphics.setColor(LOCK_COLOR)
    love.graphics.setLineWidth(1.5)
    love.graphics.arc("line", "open", x + 10, y + 10, 3, math.pi, 2 * math.pi, 8)
    love.graphics.rectangle("fill", x + 6, y + 10, 8, 6, 1)
end


function CharacterScreen:drawSlots(key, inventory, gridW, gridH, hovered, isPlayer)
    -- Draws an inventory grid onto the canvas kept as self[key] and returns it
    -- The player one has the hotbar row(its selected slot outlined in gold) and the locks
    if self[key] == nil or self[key]:getWidth() ~= gridW or self[key]:getHeight() ~= gridH then
        self[key] = love.graphics.newCanvas(gridW, gridH)
    end
    love.graphics.push("all")
    love.graphics.setCanvas(self[key])
    love.graphics.origin()
    love.graphics.clear(0, 0, 0, 0)
    for i, slot in ipairs(inventory.slots) do
        local x = ((i - 1) % COLUMNS) * CELL
        local y = math.floor((i - 1) / COLUMNS) * CELL
        local selected = isPlayer and i == self.owner.hotbarSlot
        Theme.slot(x + 2, y + 2, CELL - 4, CELL - 4, i == hovered and HOVER_EDGE or (selected and SELECTED_EDGE or nil),
            isPlayer and i <= HOTBAR_SIZE and HOTBAR_SLOT_COLOR or nil)
        if slot then
            drawStack(slot, x, y)
        end
        if isPlayer and inventory.locked[i] then
            drawLock(x, y)
        end
    end
    love.graphics.pop()
    return self[key]
end


function CharacterScreen:drawHeld()
    -- The stack in the hand follows the mouse, drawn over every window
    if self.held == nil then
        return
    end
    local mx, my = love.mouse.getPosition()
    love.graphics.push("all")
    love.graphics.origin()
    drawStack(self.held, mx - CELL / 2, my - CELL / 2)
    love.graphics.pop()
end


function CharacterScreen:hoveredStack()
    -- The stack under the mouse in any part of the screen, nil for none
    -- (crafting rows show what they make)
    local panel = self:blockPanel()
    if panel ~= nil and panel.hoveredStack ~= nil then
        local stack = panel:hoveredStack(self.block)
        if stack ~= nil then
            return stack
        end
    end
    if self.hoveredEquip ~= nil then
        return self.owner.equipment[self.hoveredEquip] or nil
    end
    if self.hovered ~= nil then
        return self.owner.inventory.slots[self.hovered] or nil
    end
    local recipe = self.crafting.hovered
    if recipe ~= nil and self.middle == "crafting" then
        return {item = recipe.output, count = recipe.count}
    end
    return nil
end


function CharacterScreen:drawTooltip()
    -- What the hovered item is and does, not while a stack is in the hand
    if self.held ~= nil then
        return
    end
    local stack = self:hoveredStack()
    if stack ~= nil then
        local mx, my = love.mouse.getPosition()
        ItemTooltip.draw(stack, mx, my)
    end
end


-- Closing
function CharacterScreen:throwHeld()
    -- The held stack lands in front of the player
    local x, y = self.owner.body:getWorldCenter()
    local mx = love.mouse.getX()
    local side = mx >= love.graphics.getWidth() / 2 and 1 or -1
    map.drops:spawn(self.held.item, self.held.count, x + side * TILE_SIZE, y - TILE_SIZE / 2, true, ITEM_THROW_DELAY, self.held.data)
    self.held = nil
end


function CharacterScreen:close()
    -- Whatever is still in the hand goes back to the inventory, or to the ground when it doesnt fit
    if self.held ~= nil then
        self.held.count = Inventories.addStack(self.owner.inventory, self.held)
        if self.held.count > 0 then
            self:throwHeld()
        end
        self.held = nil
    end
end

return CharacterScreen
