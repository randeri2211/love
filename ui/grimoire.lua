local Slab = require "libraries.Slab"
local MagicCircle = require "magic.magicCircle"
local Strokes = require "magic.strokes"
local Knowledge = require "magic.knowledge"
local Reactions = require "magic.reactions"
local PixelFont = require "ui.pixelFont"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- The grimoire: every rune by kind, the known ones with their shape and what they do, the unknown ones as blanks
-- Click a known rune on the left to read its page on the right
local Grimoire = {}

-- Layout
local WINDOW_W, WINDOW_H = 1000, 596
local COLUMNS = 7
local CELL = 52             -- Smaller when there are more runes than fit(mods)
local LIST_W = COLUMNS * CELL
local PAGE_X = LIST_W + 28
local GLYPH_SIZE = 150
local MARK_ICON = 28        -- The mark shape drawn before each mark line

-- Colors
local STAGE_COLOR = Theme.COLORS.stage
local UNKNOWN_COLOR = {0.3, 0.28, 0.42, 1}
local SELECT_COLOR = Theme.COLORS.banner
local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local LORE_COLOR = Theme.COLORS.header

-- The list's parts in order, an element is a modifier with a part of its own
local GROUPS = {{"form", "Forms", "Form"}, {"modifier", "Modifiers", "Modifier"}, {"element", "Elements", "Element"}, {"trigger", "Triggers", "Trigger"}}


function Grimoire:new(owner)
    local grimoire = {}
    setmetatable(grimoire, self)
    self.__index = self

    grimoire.owner = owner
    grimoire.selected = nil     -- Rune name whose page is open
    grimoire.sheet = Sheet:new("GrimoireSheet")
    grimoire.scroll = 0         -- Pixels the page is scrolled down
    grimoire.pageOver = false   -- True while the mouse is over the page's text
    return grimoire
end


local function groupOf(rune)
    return rune.element ~= nil and "element" or rune.kind
end


function Grimoire.groups()
    -- Every rune by part, each part by name: {title, runes, name of one}
    local groups, byKind = {}, {}
    for i, info in ipairs(GROUPS) do
        groups[i] = {title = info[2], runes = {}, one = info[3]}
        byKind[info[1]] = groups[i]
    end
    for name, rune in pairs(RUNE_REGISTRY) do
        table.insert(byKind[groupOf(rune)].runes, rune)
    end
    for i, group in ipairs(groups) do
        table.sort(group.runes, function(a, b) return a.name < b.name end)
    end
    return groups
end


function Grimoire:select(name)
    if self.selected ~= name then
        self.selected, self.scroll = name, 0
    end
end


function Grimoire:wheel(dy)
    -- Mouse wheel over the page scrolls it, true when it did
    if self.pageOver then
        self.scroll = self.scroll - dy * Sheet.LINE * 2
        return true
    end
    return false
end


function Grimoire:update()
    local w, h = love.graphics.getDimensions()
    local groups = Grimoire.groups()
    local knowledge = self.owner.knowledge
    if self.selected == nil or not Knowledge.knows(knowledge, self.selected) then
        self:select(nil)
        for i, group in ipairs(groups) do
            for j, rune in ipairs(group.runes) do
                if self.selected == nil and Knowledge.knows(knowledge, rune.name) then
                    self:select(rune.name)
                end
            end
        end
    end

    Slab.BeginWindow("Grimoire", {
        Title = "Grimoire", X = math.floor(w / 2 - WINDOW_W / 2), Y = math.floor(h / 2 - WINDOW_H / 2) - 20, W = WINDOW_W, H = WINDOW_H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local pageW, pageH = Sheet.inner(WINDOW_W, WINDOW_H)
        sheet:begin(pageW, pageH)
        self:list(sheet, groups, pageH)
        if self.selected ~= nil then
            self:page(sheet, RUNE_REGISTRY[self.selected], PAGE_X, pageW - PAGE_X, pageH)
        else
            sheet:text("No runes known yet", PAGE_X, 0, HINT_COLOR)
        end
        sheet:finish()
    Slab.EndWindow()
end


function Grimoire:list(sheet, groups, bottom)
    -- Every rune as a seal, part by part
    local knowledge = self.owner.knowledge
    local known, total = Knowledge.counts(knowledge)
    bottom = bottom - Sheet.LINE
    sheet:text(string.format("%d of %d known", known, total), 0, bottom, HINT_COLOR)
    if known < total then
        sheet:text("Glyph walls teach more", 0, bottom, HINT_COLOR, "right", LIST_W)
    end
    -- Smaller seals when they wouldnt fit
    local cell, columns, rows = CELL, COLUMNS, nil
    repeat
        rows = 0
        for i, group in ipairs(groups) do
            rows = rows + math.ceil(#group.runes / columns)
        end
        local fits = rows * cell + #groups * (Sheet.HEADING_H + 6) <= bottom
        if not fits then
            columns = columns + 1
            cell = math.floor(LIST_W / columns)
        end
    until fits or cell <= 20

    local y = 0
    for i, group in ipairs(groups) do
        y = sheet:heading(group.title, 0, y, LIST_W)
        for j, rune in ipairs(group.runes) do
            local left, top = (j - 1) % columns * cell, y + math.floor((j - 1) / columns) * cell
            self:seal(sheet, rune, left, top, cell, knowledge)
        end
        y = y + math.ceil(#group.runes / columns) * cell + 6
    end
end


function Grimoire:seal(sheet, rune, x, y, cell, knowledge)
    -- One rune of the list, a click opens its page
    local cx, cy, radius = x + cell / 2, y + cell / 2, cell * 0.41
    love.graphics.setColor(MagicCircle.SLOT_BG_COLOR)
    love.graphics.circle("fill", cx, cy, radius, 32)
    if not Knowledge.knows(knowledge, rune.name) then
        -- Unknown, only a blank seal
        love.graphics.setColor(UNKNOWN_COLOR)
        love.graphics.setLineWidth(1.5)
        love.graphics.circle("line", cx, cy, radius, 32)
        PixelFont.print("?", cx, cy - PixelFont.capHeight(2) / 2, 2, "center")
        return
    end
    local hovered = sheet:over(x, y, cell, cell)
    if hovered and Slab.IsMouseClicked(1) then
        self:select(rune.name)
    end
    local selected = rune.name == self.selected
    local bright = selected or hovered
    if selected then
        love.graphics.setColor(Theme.ink(SELECT_COLOR))
        love.graphics.setLineWidth(3)
        love.graphics.circle("line", cx, cy, radius + 3, 32)
    end
    love.graphics.setColor(rune.color)
    love.graphics.setLineWidth(bright and 3 or 1.5)
    love.graphics.circle("line", cx, cy, radius, 32)
    love.graphics.setColor(rune.color[1], rune.color[2], rune.color[3], bright and 1 or 0.75)
    MagicCircle.drawGlyph(rune.glyph, cx, cy, radius * 0.6, 1.4)
    -- A small dot for runes that have their tracing guide
    if Knowledge.isTemplated(knowledge, rune.name) then
        love.graphics.setColor(SELECT_COLOR)
        love.graphics.circle("fill", cx + radius * 0.55, cy + radius * 0.55, 3)
    end
end


function Grimoire.worksOn(rune)
    -- The forms a modifier works on by name, nil for a rune that goes with all of them(forms and triggers)
    if rune.kind ~= "modifier" then
        return nil
    end
    local works, all = {}, true
    for name, form in pairs(RUNE_REGISTRY) do
        if form.kind == "form" then
            if rune:worksWith(name) then
                table.insert(works, name)
            else
                all = false
            end
        end
    end
    table.sort(works)
    return all and "every form" or table.concat(works, ", ")
end


function Grimoire:page(sheet, rune, x, w, bottom)
    -- The rune drawn big with what it costs beside it, then everything the grimoire knows about it
    local knowledge = self.owner.knowledge
    love.graphics.setColor(STAGE_COLOR)
    love.graphics.rectangle("fill", x, 0, GLYPH_SIZE, GLYPH_SIZE)
    local c = GLYPH_SIZE / 2
    love.graphics.setColor(MagicCircle.SLOT_BG_COLOR)
    love.graphics.circle("fill", x + c, c, c * 0.9, 64)
    love.graphics.setColor(rune.color)
    love.graphics.setLineWidth(3)
    love.graphics.circle("line", x + c, c, c * 0.9, 64)
    MagicCircle.drawGlyph(rune.glyph, x + c, c, c * 0.55, 3)

    local left, textW = x + GLYPH_SIZE + 18, w - GLYPH_SIZE - 18
    local y = sheet:heading(rune.name, left, 0, textW)
    local kind = groupOf(rune)
    for i, info in ipairs(GROUPS) do
        if info[1] == kind then
            sheet:text(info[3], left, 0, HINT_COLOR, "right", textW)
        end
    end
    y = sheet:row("Mana", tostring(rune.manaCost), left, y, textW)
    y = sheet:row("Complexity", rune.complexity, left, y, textW)
    local works = Grimoire.worksOn(rune)
    if works ~= nil then
        y = sheet:wrapped("Works on " .. works, left, y, textW)
    end
    if Knowledge.isTemplated(knowledge, rune.name) then
        sheet:wrapped("You can trace it in the spell editor", left, y, textW, GOOD_COLOR)
    else
        local boss = Knowledge.guideFrom(rune.name)
        sheet:wrapped("No tracing guide" .. (boss and ", beat the " .. boss or ""), left, y, textW, HINT_COLOR)
    end

    -- The rest scrolls when it is longer than the page
    local top = GLYPH_SIZE + 12
    local viewH = bottom - top
    self.pageOver = sheet:over(x, top, w, viewH)
    local contentH = self.contentOf == rune.name and self.contentH or 0
    self.scroll = math.max(0, math.min(self.scroll, contentH - viewH))
    sheet:clip(x, top, w, viewH)
    local start = top - self.scroll
    local finish = self:text(sheet, rune, x, start, contentH > viewH and w - 14 or w, knowledge)
    sheet:unclip()
    self.contentOf, self.contentH = rune.name, finish - start
    sheet:scrollbar(self.scroll, contentH, x + w - 6, top, viewH)
end


function Grimoire:text(sheet, rune, x, y, w, knowledge)
    -- Its marks, what it does to others, its reactions and where it was learned, returns the y under it
    y = sheet:heading("Marks", x, y, w)
    -- Every rune says what its marks do itself(rune.markHelp, next to the code that reads them), with the shape to draw
    if rune.markHelp ~= nil then
        for i, line in ipairs(rune.markHelp) do
            if type(line) == "table" then
                love.graphics.setColor(STAGE_COLOR)
                love.graphics.rectangle("fill", x, y, MARK_ICON, MARK_ICON)
                love.graphics.setColor(rune.color)
                MagicCircle.drawGlyph(Strokes.MARK_SHAPES[line[1]] or {}, x + MARK_ICON / 2, y + MARK_ICON / 2, MARK_ICON * 0.38, 2)
                y = math.max(y + MARK_ICON, sheet:wrapped(line[2], x + MARK_ICON + 10, y + 4, w - MARK_ICON - 10)) + 4
            else
                y = sheet:wrapped(line, x, y, w, HINT_COLOR)
            end
        end
    else
        y = sheet:wrapped(rune.readMarks ~= nil and "Reads marks drawn around it" or "None", x, y, w, HINT_COLOR)
    end
    -- What it does to runes after it in the flow, the rune says it itself(rune.affectsHelp, next to its affects)
    if rune.affectsHelp ~= nil or rune.affects ~= nil then
        y = sheet:heading("Runes after it", x, y + 8, w)
        y = sheet:wrapped(rune.affectsHelp or "Changes runes after it in the flow", x, y, w)
    end

    -- An element's reactions with the others, the ones not seen yet only say with what
    if rune.element ~= nil then
        y = sheet:heading("Reactions", x, y + 8, w)
        for i, reaction in ipairs(Reactions.LIST) do
            local a, b = reaction.elements[1], reaction.elements[2]
            if a == rune.element or b == rune.element then
                local other = a == rune.element and b or a
                if knowledge.reactions[reaction.name] then
                    y = sheet:wrapped("With " .. other .. ", " .. reaction.name .. ": " .. reaction.text, x, y, w)
                else
                    y = sheet:wrapped("With " .. other .. ": not seen yet", x, y, w, HINT_COLOR)
                end
            end
        end
    end

    local where = Knowledge.where(knowledge, rune.name)
    if where ~= nil or rune.lore ~= nil then
        y = sheet:heading("Notes", x, y + 8, w)
        if rune.lore ~= nil then
            y = sheet:wrapped(rune.lore, x, y, w, LORE_COLOR)
        end
        if where ~= nil then
            y = sheet:wrapped(where, x, y, w, HINT_COLOR)
        end
    end
    return y
end

return Grimoire
