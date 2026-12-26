local Slab = require "libraries.Slab"
local Theme = require "ui.theme"
local Sound = require "world_utils.sound"

-- One drawn page that fills a Slab window: columns, headings with a line, rows of a name and a value, and buttons,
-- placed by x and y from the page's corner. Slab only stacks its widgets, a wide window wants them side by side
-- Used every frame inside its window: sheet:begin(w, h), draw, sheet:finish()
-- What it draws also says what the mouse does there: over(x, y, w, h) and button(...) answer for this frame
local Sheet = {}

Sheet.PAD_X, Sheet.PAD_Y = 12, 8        -- Empty space around the page
Sheet.LINE = 22                         -- From one row of text to the next
Sheet.HEADING_H = 30                    -- A heading with its line

local BLANK = {0, 0, 0, 0}


function Sheet:new(id)
    local sheet = {}
    setmetatable(sheet, self)
    self.__index = self
    sheet.id = id
    return sheet
end


function Sheet.inner(windowW, windowH)
    -- The page that fits in a window of that size
    return windowW - 10 - Sheet.PAD_X * 2, windowH - 12 - Sheet.PAD_Y * 2
end


function Sheet:begin(w, h, blocked)
    -- Starts the page, a menu open on top of the screen(the pause menu, the controls) takes the mouse away from it
    -- Those menus are pages too, they say themselves when they are blocked
    local cw, ch = w + Sheet.PAD_X * 2, h + Sheet.PAD_Y * 2
    if self.canvas == nil or self.canvas:getWidth() ~= cw or self.canvas:getHeight() ~= ch then
        self.canvas = love.graphics.newCanvas(cw, ch)
    end
    local x, y = Slab.GetCursorPos({Absolute = true})
    self.x, self.y = x + Sheet.PAD_X, y + Sheet.PAD_Y      -- Where the page is on screen
    local mx, my = Slab.GetMousePosition()
    self.mx, self.my = mx - self.x, my - self.y
    self.ox, self.oy = 0, 0
    if blocked == nil then
        blocked = uihandler ~= nil and (uihandler.showControls or uihandler.showPauseMenu or uihandler.showQuitConfirm)
    end
    self.blocked = blocked == true
    self.font = love.graphics.getFont()
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setFont(self.font)
    love.graphics.setCanvas({self.canvas, stencil = true})
    love.graphics.clear(BLANK)
    love.graphics.translate(Sheet.PAD_X, Sheet.PAD_Y)
end


function Sheet:shift(x, y)
    -- What follows is placed from that point of the page on(0, 0 for all of it again), for a page inside a page
    love.graphics.translate(x - self.ox, y - self.oy)
    self.mx, self.my = self.mx + self.ox - x, self.my + self.oy - y
    self.ox, self.oy = x, y
end


function Sheet:finish()
    love.graphics.pop()
    Slab.Image(self.id, {Image = self.canvas})
end


function Sheet:clip(x, y, w, h)
    -- Only this part of the page is drawn on, until unclip
    love.graphics.setScissor(x + self.ox + Sheet.PAD_X, y + self.oy + Sheet.PAD_Y, w, math.max(0, h))
end


function Sheet:unclip()
    love.graphics.setScissor()
end


function Sheet:scrollbar(offset, contentH, x, y, h)
    -- Where a list that is longer than its h is scrolled to, nothing when it all fits
    if contentH <= h then
        return
    end
    love.graphics.setColor(Theme.COLORS.barBack)
    love.graphics.rectangle("fill", x, y, 6, h)
    love.graphics.setColor(Theme.COLORS.edge)
    local barH = h * h / contentH
    love.graphics.rectangle("fill", x, math.floor(y + (h - barH) * offset / (contentH - h)), 6, math.floor(barH))
end


function Sheet:over(x, y, w, h)
    return not self.blocked and self.mx >= x and self.mx < x + w and self.my >= y and self.my < y + h
end


function Sheet:text(text, x, y, color, align, w, onDark)
    -- align "right" or "center" within w, onDark keeps a light color as it is(on a button), returns how wide the text is
    local tw = self.font:getWidth(text)
    if align == "right" then
        x = x + w - tw
    elseif align == "center" then
        x = x + math.floor((w - tw) / 2)
    end
    love.graphics.setColor(onDark and color or Theme.ink(color or Theme.COLORS.text))
    love.graphics.print(text, math.floor(x), math.floor(y))
    return tw
end


function Sheet:wrapped(text, x, y, w, color)
    -- Text over as many lines as it needs, returns the y under it
    local _, lines = self.font:getWrap(text, w)
    for i, line in ipairs(lines) do
        self:text(line, x, y, color)
        y = y + Sheet.LINE
    end
    return y
end


function Sheet:heading(text, x, y, w)
    -- A title with a line under it, returns the y under them
    self:text(text, x, y, Theme.COLORS.header)
    love.graphics.setColor(Theme.COLORS.edge)
    love.graphics.rectangle("fill", x, y + Sheet.LINE, w, 2)
    return y + Sheet.HEADING_H
end


function Sheet:row(label, value, x, y, w, color)
    -- A name at the left and its value at the right, returns the y under it
    self:text(label, x, y)
    self:text(tostring(value), x, y, color or Theme.COLORS.gold, "right", w)
    return y + Sheet.LINE
end


function Sheet:bar(ratio, x, y, w, h, color)
    love.graphics.setColor(Theme.COLORS.barEdge)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(Theme.COLORS.barBack)
    love.graphics.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", x + 2, y + 2, math.floor((w - 4) * math.max(0, math.min(1, ratio))), h - 4)
end


function Sheet:button(label, x, y, w, h, options)
    -- True when it is clicked. options: selected(lit up, the open tab), disabled, align("left")
    options = options or {}
    local C = Theme.COLORS
    local hovered = not options.disabled and self:over(x, y, w, h)
    love.graphics.setColor(C.buttonEdge)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(options.selected and C.selected or hovered and (love.mouse.isDown(1) and C.buttonPressed or C.buttonHover) or C.button)
    love.graphics.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
    if C.buttonLight then
        love.graphics.setColor(C.buttonLight)
        love.graphics.rectangle("fill", x + 2, y + 2, w - 4, 2)
    end
    love.graphics.setColor(options.disabled and C.buttonDim or C.buttonText)
    local tw = self.font:getWidth(label)
    love.graphics.print(label, math.floor(options.align == "left" and x + 10 or x + (w - tw) / 2), math.floor(y + (h - self.font:getHeight()) / 2))
    if hovered and Slab.IsMouseClicked(1) then
        Sound.ui("click")
        return true
    end
    return false
end


function Sheet:fit(text, w)
    -- The text, cut with dots at the end when it is wider than w
    if self.font:getWidth(text) <= w then
        return text
    end
    while #text > 0 and self.font:getWidth(text .. "..") > w do
        text = text:sub(1, -2)
    end
    return text .. ".."
end


function Sheet:pick(label, x, y, w)
    -- One of a list, with an arrow at each side to go through it. Returns -1 or 1 when one is clicked, else 0
    local h = 24
    local step = 0
    if self:button("<", x, y, h, h) then
        step = -1
    end
    if self:button(">", x + w - h, y, h, h) then
        step = 1
    end
    self:text(self:fit(label, w - h * 2 - 8), x + h, y + math.floor((h - self.font:getHeight()) / 2), nil, "center", w - h * 2)
    return step
end


function Sheet:check(label, value, x, y)
    -- A box to tick with its label, returns true when it is clicked
    local C = Theme.COLORS
    local size = 16
    local top = y + math.floor((self.font:getHeight() - size) / 2)
    local hovered = self:over(x, y, size + 8 + self.font:getWidth(label), Sheet.LINE)
    love.graphics.setColor(C.buttonEdge)
    love.graphics.rectangle("fill", x, top, size, size)
    love.graphics.setColor(hovered and C.buttonHover or C.button)
    love.graphics.rectangle("fill", x + 2, top + 2, size - 4, size - 4)
    if value then
        love.graphics.setColor(C.buttonText)
        love.graphics.setLineWidth(2)
        love.graphics.line(x + 4, top + 8, x + 7, top + 11, x + 12, top + 4)
    end
    self:text(label, x + size + 8, y)
    if hovered and Slab.IsMouseClicked(1) then
        Sound.ui("click")
        return true
    end
    return false
end

return Sheet
