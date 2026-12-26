local Slab = require "libraries.Slab"
local Theme = require "ui.theme"
local Players = require "entities.players"
local Knowledge = require "magic.knowledge"
local Spell = require "magic.spell"

-- What the "With your gear" lines call the params gear can change, and how they show(see SpellEditor stats)
local GEAR_COLOR = Theme.COLORS.good
local GEAR_LABELS = {
    damage = "Damage", areaRadius = "Area radius", expandTime = "Grow time", width = "Beam width", speed = "Speed",
    count = "Count", burnDps = "Burn", burnSpread = "Burn spreads", burnTime = "Burn time", frostSlow = "Frost slow",
    poisonDps = "Poison", chainDamage = "Lightning jump", lifetime = "Lifetime", reach = "Reach",
}
local function gearValue(key, value)
    if key == "count" or key == "burnSpread" then
        return string.format("%d", value)
    elseif key == "expandTime" or key == "burnTime" or key == "lifetime" then
        return string.format("%.2fs", value)
    end
    return string.format("%.1f", value)
end
local MagicCircle = require "magic.magicCircle"
local Spellbooks = require "magic.spellbooks"
local Strokes = require "magic.strokes"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Sheet = require "ui.sheet"
local Goals = require "ui.goals"

local SpellEditor = {}

-- The window, and where its columns start: spells, drawing pad, circle, what it does
local WINDOW_W, WINDOW_H = 1500, 745
local SPELLS_W = 230
local PAD_X = 250
local STAGE_X, STAGE_W = 510, 640
local INFO_X = 1170
local LIST_ROWS, LIST_ROW = 9, 28   -- Spells shown at once, and the height of each
local NAME_X = 60                   -- Where the name box starts in the spells column
local KEYS_X = 80                   -- And the key buttons

-- Colors(circle colors live in MagicCircle)
local HOVER_COLOR = {1, 1, 0.3, 1}
local INSPECT_COLOR = {0.8, 0.85, 1, 0.6}     -- Ring around the circle the stats panel shows
local HINT_COLOR = Theme.COLORS.textDim
local STAGE_COLOR = Theme.COLORS.stage
local STAGE_HINT_COLOR = {0.62, 0.62, 0.74, 0.8}      -- Hints on the stage, dark in every look

local TARGET_COLOR = {0.4, 0.9, 1, 1}         -- Ring around the slot the drawing pad draws into
local MARK_STROKE_COLOR = {0.55, 0.75, 1, 1}  -- Strokes in the mark ring
local ERROR_COLOR = Theme.COLORS.bad

-- The walkthrough of a first spell(see SpellEditor:lesson)
local LESSON_RUNE = "Damage"         -- The rune it has the player trace, one known from the start
local LESSON_COLOR = {1, 0.85, 0.45, 1}
local LESSON_H = 58

local EDITOR_DRAW_IN_TIME = 1.2    -- Seconds for the circle to draw itself when the editor opens

-- Drawing pad, in pad units the rune zone is a circle of radius 1(see magic/strokes)
local PAD_SIZE = 240                -- Pixels
local PAD_RUNE_RADIUS = 72          -- Pixels for one pad unit, the dotted divider sits here
local PAD_EDGE_RADIUS = 116         -- Pixels, outer edge of the mark ring
local PAD_POINT_SPACING = 2         -- Pixels the mouse has to move before a new point is added to a stroke

-- Rune reference under the pad
local REF_COLUMNS = 5               -- More when the runes dont fit
local GUIDE_ALPHA = 0.22            -- How faint the traced rune shows on the pad

-- Runes the pad can recognize, by where they go(the center takes forms, ring slots the rest)
local candidates = {}


function SpellEditor:new(book)
    -- Edits the spells of a spellbook component, the selected spell is the one being edited
    local editor = {}
    setmetatable(editor, self)
    self.__index = self

    editor.book = book
    editor.targets = {}             -- Clickable parts of the circle, rebuilt every frame
    editor.circleTargets = {}       -- Every circle(main and children) as a click area, rebuilt every frame
    editor.bindingKey = false       -- True while waiting for a key to bind to the spell
    editor.bindingQuick = false     -- True while waiting for a quick-cast key for the spell
    editor.quickHint = nil          -- Why the last quick-cast key was refused
    editor.closed = false
    editor.sheet = Sheet:new("SpellEditorSheet")
    editor.spellScroll = 0          -- Spells scrolled past in the list
    editor.infoScroll = 0           -- Pixels the numbers are scrolled down
    editor.spots = {}               -- Where the parts the walkthrough points at are on the page, {x, y, w, h}(see lesson)
    editor.taught = Goals.teachesSpell(Players.localPlayer)     -- It walks the player through a first spell
    editor:openSpell(Spellbooks.selectedEntry(book))

    return editor
end


function SpellEditor:openSpell(entry)
    -- Edits this spellbook entry, it also becomes the spell the shoot key casts
    -- The editor works on a draft, the spell in the spellbook only changes when the draft is written with an ink
    -- (see scribe), switching spells or closing the editor drops a draft that wasnt written
    self.entry = entry
    self.spell = Spell.fromData(entry.spell:toData())      -- Root spell being edited, the draft
    self.changed = false            -- True once the draft differs from the spell in the spellbook
    self.inspected = self.spell     -- Circle whose numbers show, picked by clicking inside a circle
    self.infoScroll = 0
    self.bindingKey = false
    self.bindingQuick = false
    self.quickHint = nil
    self.openTime = love.timer.getTime()    -- The circle draws itself in from this moment
    self.reveal = true              -- The list scrolls to it
    Spellbooks.select(self.book, entry.id)
    self:fillSlots(self.spell)
    self.target = nil               -- Slot the drawing pad draws into, {spell, slot, depth}, picked by clicking a slot
    self.guide = nil                -- Rune shown faintly on the pad to trace over, picked in the reference
    self:clearDrawing()
end


function SpellEditor:clearDrawing()
    self.strokes = {}               -- Finished strokes on the pad, lists of {x, y} in pad units
    self.currentStroke = nil        -- Stroke being drawn while the mouse is held
    self.result = nil               -- What the strokes were recognized as(see recognizeDrawing)
end


function SpellEditor:handleKey(key)
    -- Keys the editor uses while open, true when the key was used
    if self.bindingQuick then
        -- Any key the game doesnt use casts the spell while held(see magic/playerCasting)
        if Spellbooks.isFreeKey(key) then
            Spellbooks.setQuickKey(self.book, self.entry.id, key)
            self.bindingQuick, self.quickHint = false, nil
        else
            self.quickHint = key:upper() .. " is used by the game"
        end
        return true
    end
    if self.bindingKey then
        if key:match("^%d$") then
            Spellbooks.bind(self.book, key, self.entry.id)
            self.bindingKey = false
        end
        return true     -- Other keys are ignored while binding
    end
    return false
end


function SpellEditor:fillSlots(spell)
    -- Empty slots are false so ipairs doesnt stop at them, children are filled too
    for i = 1, SPELL_SLOTS do
        if spell.slots[i] == nil then
            spell.slots[i] = false
        elseif type(spell.slots[i]) == "table" and spell.slots[i][2] then
            self:fillSlots(spell.slots[i][2])
        end
    end
end


function SpellEditor:update()
    -- The whole editor is one window: the spells, the drawing pad, the circle and what it does
    local w, h = love.graphics.getDimensions()
    self.hoveredList = nil
    -- The spell's own numbers follow what is in the circle(compiling the root also compiles every child)
    self.spell:getParams()
    -- The picked slot and the shown circle can disappear(their trigger cleared)
    if self.target ~= nil and self:circlePath(self.spell, self.target.spell, "") == nil then
        self.target = nil
    end
    if self:circlePath(self.spell, self.inspected, "") == nil then
        self.inspected = self.spell
    end

    Slab.BeginWindow("SpellEditor", {
        Title = "Spell editor", X = math.floor(w / 2 - WINDOW_W / 2), Y = math.floor(h / 2 - WINDOW_H / 2), W = WINDOW_W, H = WINDOW_H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local pageW, pageH = Sheet.inner(WINDOW_W, WINDOW_H)
        sheet:begin(pageW, pageH)
        local nameY = self:spellList(sheet, 0, SPELLS_W, pageH)
        self:drawPad(sheet, PAD_X, pageH)
        self:canvas(sheet, STAGE_X, STAGE_W, pageH)
        self:info(sheet, INFO_X, pageW - INFO_X, pageH)
        self:drawLesson(sheet)
        sheet:finish()

        -- The name box is Slab's, on top of the page(Id per spell so switching spells shows the right name)
        Slab.SetCursorPos(sheet.x + NAME_X, sheet.y + nameY, {Absolute = true})
        if Slab.Input("SpellName" .. self.entry.id, {Text = self.entry.name, ReturnOnText = true, W = SPELLS_W - NAME_X}) then
            self.entry.name = Slab.GetInputText()
        end
    Slab.EndWindow()
end


function SpellEditor:wheel(dy)
    -- Mouse wheel over the spells or the numbers scrolls them
    if self.hoveredList == "spells" then
        self.spellScroll = self.spellScroll - dy
    elseif self.hoveredList == "info" then
        self.infoScroll = self.infoScroll - dy * Sheet.LINE * 2
    end
end


-- A first spell
function SpellEditor:lesson()
    -- What to do now for a first spell of the player's own, and where on the page. It follows what is in the editor, so going
    -- back, clearing or trying something else is never wrong. Nil when there is nothing to teach
    if not self.taught then
        return nil
    end
    local drawn = #self.strokes >= #RUNE_REGISTRY[LESSON_RUNE].glyph      -- Not after the first of its lines
    if self.wrote then
        return "That is your spell. It is picked already: close this (" .. SPELL_EDITOR_KEY:upper() .. ") and cast it. A better drawing makes it stronger"
    elseif self.spell:hasPending() then
        return "The rune is in. Write the spell with your ink to keep it, or draw more runes first", "write"
    elseif not self.lessonSpell then
        return "Click New, for a spell of your own next to the ones you have", "new"
    elseif self.target == nil or self.target.slot == "core" then
        return "The middle is the form, a bullet. The slots around it change it: click an empty one", "slot"
    elseif drawn and self.result ~= nil and self.result.name ~= nil and self.result.problem == nil then
        return "It reads as " .. self.result.name .. ". Place it in the slot, or Clear and draw it better", "place"
    elseif drawn then
        return "It isnt read as a rune yet. Go on, or Clear it and follow the faint lines", "clear"
    elseif self.guide == nil and #self.strokes == 0 then
        return "Click the " .. LESSON_RUNE .. " rune to see how it is drawn", "rune"
    end
    return "Hold the left mouse button and draw over the faint lines, one after the other", "pad"
end


function SpellEditor:drawLesson(sheet)
    -- The step on the stage, and a pulsing frame around what it is about
    local text, spot = self:lesson()
    if text == nil then
        return
    end
    local x, y, w = STAGE_X + 8, 34, STAGE_W - 16
    Theme.panel(x, y, w, LESSON_H, Theme.COLORS.overlay, LESSON_COLOR)
    local _, lines = sheet.font:getWrap(text, w - 110)
    for i, line in ipairs(lines) do
        sheet:text(line, x + 10, y + 8 + (i - 1) * Sheet.LINE, LESSON_COLOR, nil, nil, true)
    end
    if sheet:button(self.wrote and "OK" or "Skip", x + w - 82, y + 14, 72, 28) then
        Goals.skipLesson(Players.localPlayer)
        self.taught = false
    end

    local pulse = 0.7 + 0.3 * math.sin(love.timer.getTime() * 5)
    love.graphics.setColor(LESSON_COLOR[1], LESSON_COLOR[2], LESSON_COLOR[3], pulse)
    love.graphics.setLineWidth(3)
    if spot == "slot" then
        for i, target in ipairs(self.targets) do
            if target.slot ~= "core" and not target.spell.slots[target.slot] then
                love.graphics.circle("line", target.x, target.y, target.radius + 5, 48)
            end
        end
    elseif spot ~= nil and self.spots[spot] ~= nil then
        local at = self.spots[spot]
        love.graphics.rectangle("line", at[1] - 4, at[2] - 4, at[3] + 8, at[4] + 8)
    end
end


-- Spells
function SpellEditor:spellList(sheet, x, w, bottom)
    -- Every spell in the spellbook with its keys, buttons to manage them, the open one's name, keys and aim, and writing it
    -- Returns the y of the name box
    local spells = self.book.spells
    local y = sheet:heading("Spells", x, 0, w)
    local listH = LIST_ROWS * LIST_ROW
    if sheet:over(x, y, w, listH) then
        self.hoveredList = "spells"
    end
    if self.reveal then
        self.reveal = false
        for i, entry in ipairs(spells) do
            if entry == self.entry then
                self.spellScroll = math.max(i - LIST_ROWS, math.min(self.spellScroll, i - 1))
            end
        end
    end
    self.spellScroll = math.max(0, math.min(self.spellScroll, #spells - LIST_ROWS))
    local rowW = #spells > LIST_ROWS and w - 10 or w
    for row = 1, LIST_ROWS do
        local entry = spells[row + self.spellScroll]
        if entry ~= nil then
            local top = y + (row - 1) * LIST_ROW
            local quick = Spellbooks.quickKeyFor(self.book, entry.id)
            local keys = (Spellbooks.keyFor(self.book, entry.id) or "") .. (quick and " " .. quick:upper() or "")
            local keysW = sheet.font:getWidth(keys)
            if sheet:button(sheet:fit(entry.name, rowW - keysW - 30), x, top, rowW, LIST_ROW - 2, {align = "left", selected = entry == self.entry})
                and entry ~= self.entry then
                self:openSpell(entry)
            end
            sheet:text(keys, x, top + math.floor((LIST_ROW - 2 - sheet.font:getHeight()) / 2), Theme.COLORS.buttonText, "right", rowW - 10, true)
        end
    end
    sheet:scrollbar(self.spellScroll * LIST_ROW, #spells * LIST_ROW, x + w - 6, y, listH - 2)
    y = y + listH + 6

    -- Three buttons in a row, the last spell cant be deleted
    local third = math.floor((w - 12) / 3)
    self.spots.new = {x, y, third, 28}
    if sheet:button("New", x, y, third, 28) then
        self:openSpell(Spellbooks.add(self.book, "Spell " .. self.book.nextId, Spell:new("Bullet", {})))
        self.lessonSpell = true
    end
    if sheet:button("Copy", x + third + 6, y, third, 28) then
        self:openSpell(Spellbooks.duplicate(self.book, self.entry.id))
    end
    if sheet:button("Delete", x + (third + 6) * 2, y, third, 28, {disabled = #spells <= 1}) then
        if Spellbooks.remove(self.book, self.entry.id) then
            self:openSpell(Spellbooks.selectedEntry(self.book))
        end
    end
    y = y + 38

    sheet:text("Name", x, y + 3)
    local nameY = y
    y = y + 32
    y = self:keyRows(sheet, x, y, w)
    self:writing(sheet, x, y + 8, w, bottom)
    return nameY
end


function SpellEditor:keyRows(sheet, x, y, w)
    -- The keys and the aim of the open spell, returns the y under them
    local at, buttonW = x + KEYS_X, w - KEYS_X
    -- The number key that picks the spell for the cast button
    sheet:text("Number", x, y + 4)
    if sheet:button(self.bindingKey and "Press 0-9" or Spellbooks.keyFor(self.book, self.entry.id) or "none", at, y, buttonW, 26, {selected = self.bindingKey}) then
        self.bindingKey, self.bindingQuick = not self.bindingKey, false
    end
    y = y + 30

    -- Quick-cast: a key that casts this spell while held, besides picking it and the cast button
    local quick = Spellbooks.quickKeyFor(self.book, self.entry.id)
    sheet:text("Quick", x, y + 4)
    if sheet:button(self.bindingQuick and "Press a key" or quick and quick:upper() or "none", at, y, buttonW - (quick and 30 or 0), 26, {selected = self.bindingQuick}) then
        self.bindingQuick, self.bindingKey, self.quickHint = not self.bindingQuick, false, nil
    end
    if quick ~= nil and sheet:button("x", at + buttonW - 26, y, 26, 26) then
        Spellbooks.setQuickKey(self.book, self.entry.id, nil)
    end
    y = y + 30

    -- How it aims, the mouse or the movement keys(W, A, S, D, the way the player faces when none is held)
    sheet:text("Aim", x, y + 4)
    local aim = self.entry.aim or "mouse"
    local half = math.floor((buttonW - 6) / 2)
    for i, option in ipairs({{"mouse", "Mouse"}, {"keys", "WASD"}}) do
        if sheet:button(option[2], at + (i - 1) * (half + 6), y, half, 26, {selected = aim == option[1]}) then
            self.entry.aim = option[1]
        end
    end
    y = y + 30

    local hint = nil
    if self.bindingQuick then
        hint = self.quickHint or "Held, it casts. Esc cancels"
    elseif self.bindingKey then
        hint = "Esc cancels"
    end
    if hint ~= nil then
        sheet:text(sheet:fit(hint, w), x, y, self.quickHint and self.bindingQuick and ERROR_COLOR or HINT_COLOR)
    end
    return y + Sheet.LINE
end


function SpellEditor:writing(sheet, x, y, w, bottom)
    -- Writing the draft into the spellbook, one ink item, the ink sets how strong its runes are
    if not self.changed then
        return
    end
    y = sheet:heading("Not written yet", x, y, w)
    if not self.spell:hasPending() then
        -- Only runes taken out, nothing to ink
        if sheet:button("Write changes", x, y, w, 30) then
            self:scribe(nil)
        end
        return
    end
    local inks = self:inks()
    if #inks == 0 then
        sheet:wrapped("Needs ink to write it, 2 slime gel make Slime Ink", x, y, w, HINT_COLOR)
        return
    end
    -- Best ink first, the ones that fit
    sheet:text("Write it with", x, y, HINT_COLOR)
    y = y + Sheet.LINE + 4
    for i, ink in ipairs(inks) do
        if y + 28 <= bottom then
            if i == 1 then
                self.spots.write = {x, y, w, 28}
            end
            if sheet:button(sheet:fit(Items.displayName(ink.name) .. " x" .. ink.count, w - 16), x, y, w, 28) then
                self:scribe(ink.name)
                return
            end
            y = y + 32
        end
    end
end


-- Drawing Pad
function SpellEditor:drawPad(sheet, x, bottom)
    -- Draw a rune in the middle and its marks around it, then place it into the picked slot of the draft(written
    -- into the spellbook with an ink, see scribe)
    local y = sheet:heading("Draw a rune", x, 0, PAD_SIZE)
    self.spots.pad = {x, y, PAD_SIZE, PAD_SIZE}
    self:handlePadMouse(sheet, x + PAD_SIZE / 2, y + PAD_SIZE / 2)
    self:drawPadPage(sheet, x, y)
    y = y + PAD_SIZE + 6

    -- What the drawing is recognized as
    local result = self.result
    local top = y
    if result ~= nil then
        if result.name ~= nil then
            sheet:row(result.name, string.format("%.0f%%", result.quality * 100), x, y, PAD_SIZE)
        else
            sheet:text("Not recognized", x, y, ERROR_COLOR)
        end
        y = y + Sheet.LINE
        if result.problem ~= nil then
            sheet:wrapped(result.problem, x, y, PAD_SIZE, ERROR_COLOR)
        elseif result.reading ~= nil then
            local rune = RUNE_REGISTRY[result.name]
            sheet:wrapped(rune.describeMarks and rune:describeMarks(result.reading) or "Marks read", x, y, PAD_SIZE)
        elseif #result.marks > 0 then
            sheet:wrapped(#result.marks .. " marks, " .. (result.name or "this rune") .. " doesnt use them", x, y, PAD_SIZE, HINT_COLOR)
        end
    elseif self.target == nil then
        sheet:wrapped("Pick a slot in the circle first", x, y, PAD_SIZE, HINT_COLOR)
    else
        sheet:wrapped("Rune inside the dotted line, marks around it", x, y, PAD_SIZE, HINT_COLOR)
    end
    y = top + Sheet.LINE * 4 + 2

    local third = math.floor((PAD_SIZE - 12) / 3)
    local canPlace = self.target ~= nil and result ~= nil and result.name ~= nil and result.problem == nil
    self.spots.place = {x, y, third, 28}
    self.spots.clear = {x + (third + 6) * 2, y, third, 28}
    if sheet:button("Place", x, y, third, 28, {disabled = not canPlace, selected = canPlace}) then
        self:place(self.target, result.name, {quality = result.quality, marks = result.reading, strokes = self.strokes})
        self:clearDrawing()
    end
    if sheet:button("Undo", x + third + 6, y, third, 28, {disabled = #self.strokes == 0}) then
        table.remove(self.strokes)
        self:recognizeDrawing()
    end
    if sheet:button("Clear", x + (third + 6) * 2, y, third, 28, {disabled = #self.strokes == 0}) then
        self:clearDrawing()
    end
    self:runeReference(sheet, x, y + 36, bottom - Sheet.LINE * 2)
end


function SpellEditor:runeReference(sheet, x, y, bottom)
    -- Icons of the runes that fit the picked slot, hover for details, click one to trace it on the pad
    local runes = {}
    local target = self.target or {slot = 1}
    for i, candidate in ipairs(self:candidatesFor(target)) do
        table.insert(runes, RUNE_REGISTRY[candidate.name])
    end
    -- A guide from the other kind of slot doesnt help here
    if self.guide ~= nil and self:placeKindMismatch(target, self.guide) then
        self.guide = nil
    end

    -- As many columns as it takes for every rune to fit
    local columns = REF_COLUMNS
    while math.ceil(#runes / columns) * math.floor(PAD_SIZE / columns) > bottom - y do
        columns = columns + 1
    end
    local cell = math.floor(PAD_SIZE / columns)
    local radius = cell * 0.4
    local knowledge = Players.localPlayer.knowledge
    local hovered = nil
    love.graphics.setColor(STAGE_COLOR)
    love.graphics.rectangle("fill", x, y, PAD_SIZE, math.ceil(#runes / columns) * cell)
    for i, rune in ipairs(runes) do
        local left, top = x + (i - 1) % columns * cell, y + math.floor((i - 1) / columns) * cell
        local cx, cy = left + cell / 2, top + cell / 2
        if rune.name == LESSON_RUNE then
            self.spots.rune = {left, top, cell, cell}
        end
        if sheet:over(left, top, cell, cell) then
            hovered = rune
        end
        -- Same look as a slot in the magic circle, brighter when hovered or traced
        local bright = rune == hovered or rune.name == self.guide
        love.graphics.setColor(MagicCircle.SLOT_BG_COLOR)
        love.graphics.circle("fill", cx, cy, radius, 32)
        love.graphics.setColor(rune.color[1], rune.color[2], rune.color[3], bright and 1 or 0.7)
        love.graphics.setLineWidth(bright and 3 or 1.5)
        love.graphics.circle("line", cx, cy, radius, 32)
        MagicCircle.drawGlyph(rune.glyph, cx, cy, radius * 0.6, 1.4)
        -- Runes without their template get a small open ring, they cant be traced
        if not Knowledge.isTemplated(knowledge, rune.name) then
            love.graphics.setColor(MagicCircle.RING_COLOR[1], MagicCircle.RING_COLOR[2], MagicCircle.RING_COLOR[3], 0.7)
            love.graphics.setLineWidth(1.5)
            love.graphics.circle("line", cx + radius * 0.8, cy + radius * 0.8, 4, 12)
        end
    end
    -- Only runes with their template can be traced, the others are drawn from memory
    if hovered ~= nil and Slab.IsMouseClicked(1) then
        self.guide = self.guide ~= hovered.name and Knowledge.isTemplated(knowledge, hovered.name) and hovered.name or nil
    end

    y = bottom + 2
    if hovered ~= nil then
        sheet:row(hovered.name, tostring(hovered.manaCost) .. " mana", x, y, PAD_SIZE)
        local traced = Knowledge.isTemplated(knowledge, hovered.name)
        sheet:text(traced and "Click to trace it" or "No guide, from memory", x, y + Sheet.LINE, HINT_COLOR)
    elseif self.guide ~= nil then
        sheet:wrapped("Tracing " .. self.guide .. ", click it to hide", x, y, PAD_SIZE, HINT_COLOR)
    else
        sheet:wrapped("Click a rune to trace it on the pad", x, y, PAD_SIZE, HINT_COLOR)
    end
end


function SpellEditor:placeKindMismatch(target, runeName)
    -- True when a rune is the wrong kind for the slot(forms only go in the center)
    local isForm = RUNE_REGISTRY[runeName].kind == "form"
    return isForm ~= (target.slot == "core")
end


function SpellEditor:targetLabel()
    local place = " slot " .. self.target.slot
    if self.target.slot == "core" then
        place = " center"
    end
    return "Drawing into: " .. self:circlePath(self.spell, self.target.spell, "Main circle") .. place
end


function SpellEditor:handlePadMouse(sheet, cx, cy)
    -- Records strokes while the left mouse button is held on the pad, cx, cy is the pad center on the page
    local mx, my = sheet.mx, sheet.my
    local px, py = (mx - cx) / PAD_RUNE_RADIUS, (my - cy) / PAD_RUNE_RADIUS
    local onPad = distance(mx, my, cx, cy) <= PAD_EDGE_RADIUS

    if self.currentStroke == nil then
        if Slab.IsMouseClicked(1) and onPad and self.target ~= nil and not sheet.blocked then
            self.currentStroke = {{px, py}}
        end
    elseif Slab.IsMouseDown(1) then
        local last = self.currentStroke[#self.currentStroke]
        if distance(px, py, last[1], last[2]) * PAD_RUNE_RADIUS >= PAD_POINT_SPACING then
            table.insert(self.currentStroke, {px, py})
        end
    else
        -- Stroke finished, the drawing is recognized again with it
        table.insert(self.strokes, self.currentStroke)
        self.currentStroke = nil
        self:recognizeDrawing()
    end
end


function SpellEditor:recognizeDrawing()
    -- Rune zone strokes are matched against the runes that fit the picked slot, ring strokes are read as marks
    if #self.strokes == 0 or self.target == nil then
        self.result = nil
        return
    end
    local runeStrokes, markStrokes = Strokes.splitZones(self.strokes, 1)
    local name, quality = Strokes.recognize(runeStrokes, self:candidatesFor(self.target))
    -- A templated rune never counts as drawn worse than TEMPLATE_QUALITY
    if name ~= nil and Knowledge.isTemplated(Players.localPlayer.knowledge, name) then
        quality = math.max(quality, TEMPLATE_QUALITY)
    end

    -- The recognized rune reads the marks its own way, runes without readMarks ignore them
    local rune = name and RUNE_REGISTRY[name]
    local marks = Strokes.readMarks(markStrokes, 0, 0, rune and rune.markKinds)
    local reading, markProblem = nil, nil
    if rune and rune.readMarks ~= nil and #marks > 0 then
        reading, markProblem = rune:readMarks(marks)
    end

    local problem = nil
    if name ~= nil then
        problem = self:placeProblem(self.target, name) or markProblem
    elseif #runeStrokes == 0 then
        problem = "Draw the rune inside the dotted line"
    end
    self.result = {name = name, quality = quality, marks = marks, reading = reading, problem = problem}
end


function SpellEditor:candidatesFor(target)
    -- Forms for the center, modifiers and triggers for the ring slots(cached, the recognizer keeps its clouds on them)
    -- Only the runes the player knows, an unknown rune drawn perfectly is still not recognized(see magic/knowledge)
    local known = {}
    for i, candidate in ipairs(self:allCandidates(target)) do
        if Knowledge.knows(Players.localPlayer.knowledge, candidate.name) then
            table.insert(known, candidate)
        end
    end
    return known
end


function SpellEditor:allCandidates(target)
    -- Every rune that fits the slot, known or not
    local key = target.slot == "core" and "core" or "ring"
    if candidates[key] == nil then
        candidates[key] = {}
        local kinds = key == "core" and {"form"} or {"modifier", "trigger"}
        for i, kind in ipairs(kinds) do
            for j, rune in ipairs(self:runesOfKind(kind)) do
                if rune.glyph ~= nil then
                    table.insert(candidates[key], {name = rune.name, glyph = rune.glyph})
                end
            end
        end
    end
    return candidates[key]
end


function SpellEditor:drawPadPage(sheet, x, y)
    -- Pad background, the mark ring edge, the dotted divider and the strokes
    love.graphics.push("all")
    sheet:clip(x, y, PAD_SIZE, PAD_SIZE)
    love.graphics.translate(x, y)
    local c = PAD_SIZE / 2
    love.graphics.setColor(STAGE_COLOR)
    love.graphics.rectangle("fill", 0, 0, PAD_SIZE, PAD_SIZE)
    love.graphics.setLineWidth(1)

    -- Faint outer edge of the mark ring
    love.graphics.setColor(MagicCircle.RING_COLOR[1], MagicCircle.RING_COLOR[2], MagicCircle.RING_COLOR[3], 0.25)
    love.graphics.circle("line", c, c, PAD_EDGE_RADIUS, 64)

    -- Dim dotted divider between the rune and its marks
    love.graphics.setColor(MagicCircle.RING_COLOR[1], MagicCircle.RING_COLOR[2], MagicCircle.RING_COLOR[3], 0.45)
    local dashes = 40
    for k = 0, dashes - 1, 2 do
        local a1 = k * 2 * math.pi / dashes
        love.graphics.arc("line", "open", c, c, PAD_RUNE_RADIUS, a1, a1 + 2 * math.pi / dashes, 4)
    end

    -- Rune picked in the reference, faint so the drawing goes over it
    if self.guide ~= nil then
        local rune = RUNE_REGISTRY[self.guide]
        love.graphics.setColor(rune.color[1], rune.color[2], rune.color[3], GUIDE_ALPHA)
        MagicCircle.drawGlyph(rune.glyph, c, c, PAD_RUNE_RADIUS * 0.7, 3)
    end

    -- Strokes, the rune zone in the recognized rune color and marks in their own color
    love.graphics.setLineWidth(3)
    love.graphics.setLineJoin("bevel")
    local runeColor = {1, 1, 1, 1}
    if self.result ~= nil and self.result.name ~= nil then
        runeColor = RUNE_REGISTRY[self.result.name].color
    end
    local runeStrokes, markStrokes = Strokes.splitZones(self.strokes, 1)
    self:drawPadStrokes(runeStrokes, runeColor, c)
    self:drawPadStrokes(markStrokes, MARK_STROKE_COLOR, c)
    if self.currentStroke ~= nil then
        self:drawPadStrokes({self.currentStroke}, {1, 1, 1, 1}, c)
    end

    love.graphics.pop()
end


function SpellEditor:drawPadStrokes(strokes, color, c)
    love.graphics.setColor(color)
    for i, stroke in ipairs(strokes) do
        if #stroke == 1 then
            love.graphics.circle("fill", c + stroke[1][1] * PAD_RUNE_RADIUS, c + stroke[1][2] * PAD_RUNE_RADIUS, 2)
        else
            local points = {}
            for j, p in ipairs(stroke) do
                table.insert(points, c + p[1] * PAD_RUNE_RADIUS)
                table.insert(points, c + p[2] * PAD_RUNE_RADIUS)
            end
            love.graphics.line(points)
        end
    end
end


function SpellEditor:runesOfKind(kind)
    -- Registered runes of a kind sorted by name
    local runes = {}
    for name, rune in pairs(RUNE_REGISTRY) do
        if rune.kind == kind then
            table.insert(runes, rune)
        end
    end
    table.sort(runes, function(a, b) return a.name < b.name end)
    return runes
end


-- The circle
function SpellEditor:canvas(sheet, x, w, bottom)
    -- The magic circle on its stage: a click picks the slot to draw into or the circle to show, a right click empties a slot
    -- The title says when the circle is a draft that isnt in the spellbook yet
    local y = sheet:heading(self.changed and "Magic circle (draft)" or "Magic circle", x, 0, w)
    if self.target ~= nil then
        sheet:text(self:targetLabel(), x, 0, TARGET_COLOR, "right", w)
    end
    local h = bottom - y
    local cx, cy = x + w / 2, y + h / 2

    -- Full size, smaller only when the circles its triggers cast dont fit
    local far = 0
    MagicCircle.layout(self.spell, 0, 0, 1, 1, {ring = function(rx, ry, radius, scale)
        far = math.max(far, math.max(math.abs(rx) / w, math.abs(ry) / h) + (radius + MagicCircle.SLOT_RADIUS * scale + 12) / math.min(w, h))
    end})
    local scale = math.min(1, 0.5 / far)

    self.targets, self.circleTargets = {}, {}
    self:collectTargets(cx, cy, scale)
    local target, circle = nil, nil
    if sheet:over(x, y, w, h) then
        target = self:targetAtMouse(sheet)
        -- Space inside a circle but not on a rune picks that circle for the numbers
        circle = target == nil and self:circleAtMouse(sheet) or nil
    end

    sheet:clip(x, y, w, h)
    love.graphics.setColor(STAGE_COLOR)
    love.graphics.rectangle("fill", x, y, w, h)
    sheet:text("Click a slot to draw into it, right click empties it", x + 10, y + h - Sheet.LINE * 2 - 4, STAGE_HINT_COLOR, nil, nil, true)
    sheet:text("Click inside a circle to see what it does", x + 10, y + h - Sheet.LINE - 4, STAGE_HINT_COLOR, nil, nil, true)
    self:drawCircle(cx, cy, scale, target, circle)
    sheet:unclip()

    if target ~= nil then
        if Slab.IsMouseClicked(1) then
            -- Picks the slot the drawing pad draws into, the current drawing is read again for it
            self.target = {spell = target.spell, slot = target.slot, depth = target.depth}
            self:recognizeDrawing()
        elseif Slab.IsMouseClicked(2) then
            self:clear(target)
        end
    elseif circle ~= nil and Slab.IsMouseClicked(1) then
        self.inspected = circle.spell
        self.infoScroll = 0
    end
end


function SpellEditor:collectTargets(cx, cy, scale)
    -- Same layout as the drawing, but only remembers where the slots and circles are
    local editor = self
    MagicCircle.layout(self.spell, cx, cy, scale, 1, {
        ring = function(x, y, radius, scale, depth, spell)
            -- The whole circle out to the edge of its slots
            local outer = radius + MagicCircle.SLOT_RADIUS * scale
            table.insert(editor.circleTargets, {x = x, y = y, radius = outer, spell = spell, depth = depth})
        end,
        slot = function(x, y, radius, rune, spell, slot, depth)
            editor:addTarget(x, y, radius, spell, slot, depth)
        end,
        core = function(x, y, radius, rune, spell, depth)
            editor:addTarget(x, y, radius, spell, "core", depth)
        end,
    })
end


function SpellEditor:drawCircle(cx, cy, scale, hovered, hoveredCircle)
    -- The circle with every layer, and rings around what is picked and hovered
    local progress = (love.timer.getTime() - self.openTime) / EDITOR_DRAW_IN_TIME
    MagicCircle.draw(self.spell, cx, cy, scale, {progress = progress})

    -- Soft ring around the circle whose numbers show, fainter one around the circle under the mouse
    for i, circle in ipairs(self.circleTargets) do
        if circle.spell == self.inspected then
            love.graphics.setColor(INSPECT_COLOR)
            love.graphics.setLineWidth(2)
            love.graphics.circle("line", circle.x, circle.y, circle.radius + 6, 64)
        end
    end
    if hoveredCircle ~= nil and hoveredCircle.spell ~= self.inspected then
        love.graphics.setColor(INSPECT_COLOR[1], INSPECT_COLOR[2], INSPECT_COLOR[3], 0.25)
        love.graphics.setLineWidth(1)
        love.graphics.circle("line", hoveredCircle.x, hoveredCircle.y, hoveredCircle.radius + 6, 64)
    end

    -- Ring around the slot the drawing pad draws into
    if self.target ~= nil then
        for i, target in ipairs(self.targets) do
            if target.spell == self.target.spell and target.slot == self.target.slot then
                love.graphics.setColor(TARGET_COLOR)
                love.graphics.setLineWidth(3)
                love.graphics.circle("line", target.x, target.y, target.radius + 6, 48)
            end
        end
    end

    -- Hover ring around the slot under the mouse
    if hovered ~= nil then
        love.graphics.setColor(HOVER_COLOR)
        love.graphics.setLineWidth(2)
        love.graphics.circle("line", hovered.x, hovered.y, hovered.radius + 4, 48)
    end
end


-- Clicking
function SpellEditor:addTarget(x, y, radius, spell, slot, depth)
    -- slot is the ring index or "core"
    table.insert(self.targets, {x = x, y = y, radius = radius, spell = spell, slot = slot, depth = depth})
end


function SpellEditor:targetAtMouse(sheet)
    local mx, my = sheet.mx, sheet.my
    -- Going backwards so children drawn last are picked first
    for i = #self.targets, 1, -1 do
        local target = self.targets[i]
        if distance(mx, my, target.x, target.y) <= target.radius then
            return target
        end
    end
end


function SpellEditor:circleAtMouse(sheet)
    -- Deepest circle under the mouse, so clicking a child circle picks the child and not its parent
    local mx, my = sheet.mx, sheet.my
    local found = nil
    for i, circle in ipairs(self.circleTargets) do
        if distance(mx, my, circle.x, circle.y) <= circle.radius then
            if found == nil or circle.depth > found.depth then
                found = circle
            end
        end
    end
    return found
end


function SpellEditor:circlePath(spell, target, path)
    -- Names of the triggers leading from spell to target, nil if target isnt in the tree
    if spell == target then
        return path
    end
    for i, slot in ipairs(spell.slots) do
        local runeName, childSpell = spell:readSlot(slot)
        if childSpell ~= nil then
            local found = self:circlePath(childSpell, target, path .. " > " .. runeName)
            if found ~= nil then
                return found
            end
        end
    end
    return nil
end


function SpellEditor:placeProblem(target, runeName)
    -- Why a rune cant go in this part of the circle, nil when it can
    local rune = RUNE_REGISTRY[runeName]
    if target.slot == "core" then
        if rune.kind ~= "form" then
            return "The center takes a form rune"
        end
        return nil
    end
    if rune.kind == "form" then
        return "Forms go in the center"
    end
    if Spell.isBlocked(target.spell.core, rune.name) then
        return rune.name .. " doesnt work on " .. target.spell.core
    end
    if rune.element ~= nil then
        -- One of each element and MAX_CIRCLE_ELEMENTS in a circle, another circle(a trigger child) can have its own
        local others, count = {}, 0
        for i, slot in ipairs(target.spell.slots) do
            local name = i ~= target.slot and target.spell:readSlot(slot) or nil
            if name == rune.name then
                return "Only one " .. rune.name .. " in a circle"
            end
            if name and RUNE_REGISTRY[name].element ~= nil and not others[name] and not Spell.isBlocked(target.spell.core, name) then
                others[name] = true
                count = count + 1
            end
        end
        if count >= MAX_CIRCLE_ELEMENTS then
            return "Only " .. MAX_CIRCLE_ELEMENTS .. " elements in a circle, a trigger's circle can hold more"
        end
    end
    if rune.kind == "trigger" and target.depth >= MAX_SPELL_DEPTH then
        return "Too deep for another trigger"
    end
    return nil
end


function SpellEditor:place(target, runeName, drawing)
    -- Puts a rune into the picked part of the circle, drawing is {quality, marks, strokes} from the pad
    if self:placeProblem(target, runeName) ~= nil then
        return
    end
    local rune = RUNE_REGISTRY[runeName]
    local spell = target.spell

    drawing.pending = true     -- Gets its ink when the spell is written(see scribe)
    if target.slot == "core" then
        -- Changing the form keeps every rune, the ones the new form blocks turn inactive
        spell.core = rune.name
        spell.coreDrawing = drawing
    elseif rune.kind == "modifier" then
        spell.slots[target.slot] = {rune.name, nil, drawing = drawing}
    elseif rune.kind == "trigger" then
        -- New triggers start with a plain bullet child, swapping trigger types keeps the old child
        local _, child = spell:readSlot(spell.slots[target.slot])
        if child == nil then
            child = Spell:new("Bullet", {})
            self:fillSlots(child)
        end
        spell.slots[target.slot] = {rune.name, child, drawing = drawing}
    end

    -- Recompiling the root also recompiles every child
    self.spell.dirty = true
    self.changed = true
end


function SpellEditor:inks()
    -- The inks the player carries, best first: {name, count, power}
    local found = {}
    for name, item in pairs(ITEM_REGISTRY) do
        if item.ink ~= nil then
            local count = Inventories.count(Players.localPlayer.inventory, name)
            if count > 0 then
                table.insert(found, {name = name, count = count, power = item.ink})
            end
        end
    end
    table.sort(found, function(a, b) return a.power > b.power end)
    return found
end


function SpellEditor:scribe(ink)
    -- Writes the draft into the spellbook: its new runes get the ink, which uses one of it
    -- A draft with no new runes(only runes taken out) is written for free, ink is nil then
    if ink ~= nil and Inventories.remove(Players.localPlayer.inventory, ink, 1) < 1 then
        return
    end
    self.spell:writeInk(ink)
    self.entry.spell = Spell.fromData(self.spell:toData())
    self.changed = false
    self.wrote = self.wrote or ink ~= nil
end


function SpellEditor:clear(target)
    if target.slot ~= "core" then
        target.spell.slots[target.slot] = false
        self.spell.dirty = true
        self.changed = true
    end
end


-- What it does
function SpellEditor:info(sheet, x, w, bottom)
    -- The numbers and the runes of the shown circle, scrolled with the wheel when they are more than fits
    local inspected = self.inspected
    local isMain = inspected == self.spell
    local title = isMain and self.entry.name or (self:circlePath(self.spell, inspected, "Main circle") or "Main circle"):match("([^>]+)$"):gsub("^ ", "") .. " circle"
    local y = sheet:heading(sheet:fit(title, w), x, 0, w)
    local lines = self:infoLines(inspected, isMain)
    local h = bottom - 40 - y
    local contentH = 0
    for i, line in ipairs(lines) do
        contentH = contentH + (line.heading and Sheet.HEADING_H + 8 or Sheet.LINE)
    end
    if sheet:over(x, y, w, h) then
        self.hoveredList = "info"
    end
    self.infoScroll = math.max(0, math.min(self.infoScroll, contentH - h))
    local rowW = contentH > h and w - 12 or w
    sheet:clip(x, y, w, h)
    local top = y - self.infoScroll
    for i, line in ipairs(lines) do
        if line.heading then
            top = sheet:heading(line.heading, x, top + 8, rowW)
        else
            sheet:text(line[1], x, top, line.color)
            if line.swatch then
                sheet:bar(1, x + rowW - 100, top, 100, 16, line.swatch)
            elseif line[2] then
                local room = rowW - sheet.font:getWidth(line[1]) - 8
                sheet:text(sheet:fit(line[2], room), x, top, line.valueColor or line.color or Theme.COLORS.gold, "right", rowW)
            end
            top = top + Sheet.LINE
        end
    end
    sheet:unclip()
    sheet:scrollbar(self.infoScroll, contentH, x + w - 6, y, h)

    local half = math.floor((w - 8) / 2)
    if sheet:button("Clear circle", x, bottom - 30, half, 30) then
        self.spell.core = "Bullet"
        self.spell.coreDrawing = nil
        self.spell.slots = {}
        self:fillSlots(self.spell)
        self.spell.dirty = true
        self.changed = true
        self.inspected = self.spell
        self.target = nil
    end
    if sheet:button("Done", x + w - half, bottom - 30, half, 30) then
        self.closed = true
    end
end


function SpellEditor:infoLines(inspected, isMain)
    -- What a circle costs and does, a list of {name, value, color, valueColor}, {name, swatch = color} and
    -- {heading = title}
    local me = Players.localPlayer
    local params = inspected:getParams()
    local lines = {}
    local function add(name, value, color, valueColor)
        table.insert(lines, {name, value, color = color, valueColor = valueColor})
    end
    local function heading(text)
        table.insert(lines, {heading = text})
    end

    -- What the player pays with its wand or staff, and what each trigger costs when it happens
    add("Mana", tostring(inspected:getManaCost(me)))
    for event, children in pairs(params.triggers) do
        for i, child in ipairs(children) do
            add("  " .. event, "+" .. child:getManaCost(me))
        end
    end
    if isMain then
        -- Complexity against the player limit, red when the spell is too complex to cast
        local most = inspected:getMaxComplexity(me)
        local over = params.complexity > most
        add("Complexity", params.complexity .. " / " .. most, over and ERROR_COLOR or nil)
        if over then
            add("Too complex to cast", nil, ERROR_COLOR)
        end
    else
        -- Child circles count toward the main circle complexity and skip cooldowns
        add("Complexity", params.complexity .. ", in main")
    end
    if params.complexityScale < 1 then
        add("Complexity discount", string.format("-%.0f%%", (1 - params.complexityScale) * 100))
    end
    add("Cooldown", isMain and string.format("%.2fs", inspected:getCooldown(me)) or "none")

    -- Stats every form has, unless the form hides them(a Block deals no damage) or shows them itself(a Self duration)
    local formRune = RUNE_REGISTRY[inspected.core]
    local hidden = {}
    for key in pairs(formRune.hiddenStats or {}) do
        hidden[key] = true
    end
    for i, stat in ipairs(formRune.stats or {}) do
        hidden[stat[2]] = true
    end
    -- What a cast by the player deals, with its stats and wand or staff(see Spell:getDamage)
    local damage = inspected:getDamage(me)
    if not hidden.damage then
        add("Damage", string.format("%.1f", damage))
        add("Terrain damage", params.digs and string.format("%.1f (%.0f%%)", damage * params.terrainDamage, params.terrainDamage * 100) or "needs Dig")
    end
    if not hidden.count then
        -- A decimal count fires its whole part and has a chance at one more
        local whole = math.floor(params.count)
        if params.count > whole + 0.005 then
            add("Count", string.format("%d, %.0f%% for %d", whole, (params.count - whole) * 100, whole + 1))
        else
            add("Count", tostring(whole))
        end
    end
    if params.repeats > 1 then
        add("Repeats", tostring(params.repeats))
    end
    if not hidden.lifetime then
        add("Lifetime", string.format("%.1fs", params.lifetime))
    end
    if params.recoil > 0 then
        add("Recoil", string.format("%.0f", params.recoil * RECOIL_SPEED * params.cooldownScale))
    end
    -- Stats the form rune lists for itself(label, param name, format string or a function giving the text)
    for i, stat in ipairs(formRune.stats or {}) do
        local value = params[stat[2]]
        if value ~= nil then
            add(stat[1], type(stat[3]) == "function" and stat[3](value) or string.format(stat[3], value))
        end
    end

    -- Elements
    if params.burnDps > 0 then
        add("Burn", string.format("%.1f/s for %.1fs", params.burnDps, params.burnTime))
        if params.burnKindle > 0 then
            add("  kindles", string.format("%d%% to %d%%", math.floor((1 - KINDLE_STEP * params.burnKindle) * 100 + 0.5),
                math.floor((1 + KINDLE_STEP * params.burnKindle) * 100 + 0.5)))
        end
        if params.burnSpread > 0 then
            add("  spreads on a kill", "x" .. params.burnSpread)
        end
    end
    if params.frostSlow > 0 then
        local slow = math.min(params.frostSlow, FROST_MAX_SLOW)
        add("Frost", (slow >= 1 and "frozen" or string.format("%d%% slower", math.floor(slow * 100 + 0.5))) .. string.format(", %.1fs", params.frostTime))
        add("  hits on it", string.format("+%d%% damage", math.floor(params.frostShatter * 100 + 0.5)))
    end
    if params.poisonDps > 0 then
        add("Poison", string.format("%.1f/s for %.1fs", params.poisonDps, params.poisonTime))
        add("  stacks up to", "x" .. params.poisonMax)
    end
    if params.chainDamage > 0 then
        add("Lightning", string.format("%d%% to %d near", math.floor(params.chainDamage * 100 + 0.5), params.chainTargets))
        add("  within", string.format("%.1f tiles", params.chainRange / TILE_SIZE))
    end
    table.insert(lines, {"Color", swatch = params.color})

    -- What the trinkets, the focus and the set bonuses do to this spell when it is cast(see Spell.applyMods)
    local base = setmetatable({damage = damage}, {__index = params})
    local geared = setmetatable({damage = damage}, {__index = params})
    Spell.applyMods(geared, inspected.core, me)
    local changes = {}
    for key, value in pairs(geared) do
        if type(value) == "number" and math.abs(value - base[key]) > 0.0001 then
            table.insert(changes, key)
        end
    end
    if #changes > 0 then
        table.sort(changes)
        heading("With your gear")
        for i, key in ipairs(changes) do
            add(GEAR_LABELS[key] or key, gearValue(key, base[key]) .. " -> " .. gearValue(key, geared[key]), nil, GEAR_COLOR)
        end
    end

    -- Every rune of the circle: how well it was drawn and its ink(see Spell.inkPower), new ones until written
    heading("Runes")
    local function inkLine(name, drawing)
        local quality = drawing and string.format("%.0f%%", drawing.quality * 100) or "full"
        local ink = drawing and drawing.pending and "not written" or Items.displayName(drawing and drawing.ink or DEFAULT_INK)
        local rune = RUNE_REGISTRY[name]
        add(name, quality .. " " .. ink, rune and rune.color or HINT_COLOR, HINT_COLOR)
    end
    inkLine(inspected.core, inspected.coreDrawing)
    for i, slot in ipairs(inspected.slots) do
        local runeName, child, drawing = inspected:readSlot(slot)
        if runeName then
            inkLine(runeName, drawing)
        end
    end
    return lines
end

return SpellEditor
