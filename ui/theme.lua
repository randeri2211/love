local Slab = require "libraries.Slab"
local Region = require "libraries.Slab.Internal.UI.Region"
local SlabCursor = require "libraries.Slab.Internal.Core.Cursor"
local DrawCommands = require "libraries.Slab.Internal.Core.DrawCommands"
local PixelFont = require "ui.pixelFont"
local Settings = require "world_utils.settings"
local Sound = require "world_utils.sound"
local Themes = require "ui.themes"

-- The look of every menu and window, one of the looks in ui/themes picked by the player
-- Theme.apply colors the Slab windows, Theme.panel, Theme.slot and Theme.button draw the custom parts in the same look
local Theme = {}

Theme.DEFAULT = "brass"
Theme.look = nil            -- The picked look, a table of ui/themes
-- Colors by what they are for. A screen can keep one of these tables: picking another look changes the numbers inside
-- them and never the tables, so what is on the screen changes with it
Theme.COLORS = {}
local C = Theme.COLORS

local BUTTON_TEXT_SCALE = 3
local BUTTON_SMALL_TEXT_SCALE = 2
local CORNER = 4        -- Pixels cut from each panel corner, chunky like the pixel art
local PIXEL = 2         -- Screen pixels an art pixel of a frame
local OUT = 6           -- Pixels a frame reaches out around its window, so nothing inside has to move
local FRAMES_KEPT = 40  -- Pictures of frames kept, one a window size

local frames, frameCount = {}, 0
local inks = setmetatable({}, {__mode = "k"})             -- Color of a text -> the same color dark enough to read on a light panel


function Theme.set(name)
    -- Picks a look by name, one that isnt there(a mod that was removed) gives the default
    local look = Themes.byName[name] or Themes.byName[Theme.DEFAULT]
    if look == Theme.look then
        return
    end
    Theme.look = look
    for key, color in pairs(look.colors) do
        C[key] = C[key] or {}
        for i = 1, 4 do
            C[key][i] = color[i]
        end
    end
    frames, frameCount, inks = {}, 0, setmetatable({}, {__mode = "k"})
end
Theme.set(Theme.DEFAULT)


function Theme.load()
    -- The look picked last time
    Theme.set(Settings.load().theme)
end


function Theme.pick(step)
    -- The next look in the list(-1 for the one before), remembered for every world
    for i, look in ipairs(Themes.list) do
        if look == Theme.look then
            Theme.set(Themes.list[(i - 1 + step) % #Themes.list + 1].name)
            break
        end
    end
    Settings.save({theme = Theme.look.name})
end


local function forgetClosedWindows()
    -- Slab calls ClearHotInstance for every window that closed, but a text box in that window stays "under the mouse".
    -- Then every click on the game or the menus is ignored, so whatever was inside the window is let go of too
    local clear = Region.ClearHotInstance
    Region.ClearHotInstance = function(id)
        local inside = id ~= nil and id .. "." or nil
        if inside ~= nil and Region.GetHotInstanceId():sub(1, #inside) == inside then
            clear()
        end
        clear(id)
    end
end


function Theme.apply()
    -- Colors the Slab windows and gives them the pixel font, called once after Slab.Initialize
    forgetClosedWindows()
    -- The style keeps the color tables themselves, so it follows Theme.set, and the skin below knows them again
    local style = Slab.GetStyle()
    Slab.PushFont(GAME_FONT)
    SlabCursor.SetNewLineSize(GAME_FONT:getHeight())     -- Empty lines are as tall as a line of text
    style.WindowBackgroundColor = C.panel
    style.WindowTitleFocusedColor = C.title
    style.WindowCloseBgColor = C.edge
    style.WindowCloseColor = C.panel
    style.MenuColor = C.panelLight
    style.ButtonColor = C.button
    style.ButtonHoveredColor = C.buttonHover
    style.ButtonPressedColor = C.buttonPressed
    style.ButtonDisabledTextColor = C.buttonDim
    style.RadioButtonSelectedColor = C.glow
    style.CheckBoxSelectedColor = C.buttonText
    style.TextColor = C.text
    style.TextDisabledColor = C.textDim
    style.TextHoverBgColor = C.cardHover
    style.SeparatorColor = C.edge
    style.ScrollBarColor = C.button
    style.ScrollBarHoveredColor = C.edge
    style.InputBgColor = C.input
    style.InputEditBgColor = C.input
    style.InputSelectColor = C.label
    style.InputSliderColor = C.glow
    style.MultilineTextColor = C.text
    style.ComboBoxColor = C.input
    style.ComboBoxHoveredColor = C.input
    style.ComboBoxDropDownColor = C.button
    style.ComboBoxDropDownHoveredColor = C.buttonHover
    style.ComboBoxArrowColor = C.buttonText
    style.WindowRounding = 0
    style.ButtonRounding = 0
    style.InputBgRounding = 0
    style.CheckBoxRounding = 0
    style.ComboBoxRounding = 0
    style.ScrollBarRounding = 0
    Theme.skin()
end


local function paintFrame(w, h, titleH)
    -- A picture of a frame in art pixels, painted once for its size
    local canvas = love.graphics.newCanvas(w, h)
    local random = love.math.newRandomGenerator(w * 7919 + h)
    local brush = {}
    function brush.rect(x, y, rw, rh, color)
        if rw > 0 and rh > 0 then
            love.graphics.setColor(color)
            love.graphics.rectangle("fill", x, y, rw, rh)
        end
    end
    function brush.dot(x, y, color)
        brush.rect(x, y, 1, 1, color)
    end
    function brush.speckle(x, y, rw, rh, colors, every)
        -- Short marks of 1 to 3 pixels, the grain of the material
        for i = 1, math.max(0, rw * rh) / every do
            local px, py = x + random:random(0, math.max(0, rw - 1)), y + random:random(0, math.max(0, rh - 1))
            brush.rect(px, py, math.min(random:random(1, 3), x + rw - px), 1, colors[random:random(#colors)])
        end
    end
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    Theme.look.frame(brush, w, h, titleH, random)
    love.graphics.pop()
    -- As an image, a canvas can lose its picture when the window changes
    local image = love.graphics.newImage(canvas:newImageData())
    canvas:release()
    image:setFilter("nearest", "nearest")
    return image
end


local function frameFor(w, h, titleH)
    -- The frame around a window of w x h with a title titleH tall(0 for none), and where it goes from the window's corner
    local fw, fh = math.ceil((w + OUT * 2) / PIXEL), math.ceil((h + titleH + OUT * 2) / PIXEL)
    local strip = titleH > 0 and math.floor((titleH + OUT) / PIXEL) + 1 or 0
    local key = fw .. "x" .. fh .. "x" .. strip
    if frames[key] == nil then
        if frameCount >= FRAMES_KEPT then
            frames, frameCount = {}, 0
        end
        frames[key] = paintFrame(fw, fh, strip)
        frameCount = frameCount + 1
    end
    return frames[key]
end


local function luminance(color)
    return 0.3 * color[1] + 0.59 * color[2] + 0.11 * color[3]
end


function Theme.ink(color)
    -- A color to write with on a panel: on a light look, light colors(a rune's yellow) get darker and keep their hue
    if not Theme.look.light or luminance(color) < 0.42 then
        return color
    end
    if inks[color] == nil then
        local k = 0.34 / luminance(color)
        inks[color] = {color[1] * k, color[2] * k, color[3] * k, color[4] or 1}
    end
    return inks[color]
end


function Theme.skin()
    -- Puts the look on the Slab windows. Slab draws them as plain rectangles in the colors of its style, so the colors
    -- tell what a rectangle is: a title, a window, a button or a field, and each is drawn the way the look does it
    if Theme.skinned then
        return
    end
    Theme.skinned = true
    local rectangle, print, line = DrawCommands.Rectangle, DrawCommands.Print, DrawCommands.Line
    local buttons = {[C.button] = true, [C.buttonHover] = true, [C.buttonPressed] = true, [C.selected] = true}
    local fields = {[C.input] = true}
    local title = nil           -- The title bar of the window being drawn, until its body comes
    local face = nil            -- The last button, for the text on it
    local last = {}             -- The last thing skinned, Slab's own outline of it isnt drawn

    local function box(x, y, w, h, edge, fill, light)
        rectangle("fill", x, y, w, h, edge)
        rectangle("fill", x + PIXEL, y + PIXEL, w - PIXEL * 2, h - PIXEL * 2, fill)
        if light then
            rectangle("fill", x + PIXEL, y + PIXEL, w - PIXEL * 2, PIXEL, light)
        end
    end

    function DrawCommands.Rectangle(mode, x, y, w, h, color, ...)
        if mode == "line" and color == nil then
            if last.x == x and last.y == y and last.w == w and last.h == h then
                return
            end
            return rectangle(mode, x, y, w, h, C.edge, ...)
        end
        if mode ~= "fill" then
            return rectangle(mode, x, y, w, h, color, ...)
        end
        face = nil
        if color == C.title or color == C.panel then
            last.x, last.y, last.w, last.h = x, y, w, h
            if h == GAME_FONT:getHeight() and title == nil then
                title = {x = x, y = y, h = h}      -- The frame needs the size of the body, it waits for it
                return
            end
            if title ~= nil then
                DrawCommands.Image(math.floor(x) - OUT, math.floor(title.y) - OUT, frameFor(w, h, title.h), 0, PIXEL, PIXEL)
                if title.text then
                    print(title.text, title.textX, title.textY - 1, C.titleText, title.font)
                end
                title = nil
            else
                -- A window without a title, like the list of a combo box
                box(x - PIXEL, y - PIXEL, w + PIXEL * 2, h + PIXEL * 2, C.edge, C.panel)
            end
        elseif buttons[color] and w > PIXEL * 4 and h > PIXEL * 4 then
            face = {x = x, y = y, w = w, h = h}
            box(x, y, w, h, C.buttonEdge, color, C.buttonLight)
        elseif fields[color] then
            last.x, last.y, last.w, last.h = x, y, w, h
            box(x, y, w, h, C.inputEdge, color)
        else
            return rectangle(mode, x, y, w, h, color, ...)
        end
    end

    function DrawCommands.Print(text, x, y, color, font)
        if title ~= nil then
            title.text, title.textX, title.textY, title.font = text, x, y, font
            return
        end
        if face ~= nil and x >= face.x and x <= face.x + face.w and y >= face.y - font:getHeight() and y <= face.y + face.h then
            return print(text, x, y, (color == nil or color == C.text) and C.buttonText or color, font)
        end
        return print(text, x, y, color and Theme.ink(color), font)
    end

    local printf = DrawCommands.Printf
    function DrawCommands.Printf(text, x, y, w, align, color, font)
        return printf(text, x, y, w, align, color and Theme.ink(color), font)
    end

    function DrawCommands.Line(x1, y1, x2, y2, width, color)
        if title ~= nil then
            return      -- The line under a title, the frame has its own
        end
        return line(x1, y1, x2, y2, width, color)
    end
end


function Theme.slot(x, y, w, h, edge, fill)
    -- A sunken square for an item, edge outlines it when it is hovered or selected
    love.graphics.setColor(fill or C.slot)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(C.slotDark)
    love.graphics.rectangle("fill", x, y, w, PIXEL)
    love.graphics.rectangle("fill", x, y, PIXEL, h)
    love.graphics.setColor(C.slotLight)
    love.graphics.rectangle("fill", x + PIXEL, y + h - PIXEL, w - PIXEL, PIXEL)
    love.graphics.rectangle("fill", x + w - PIXEL, y + PIXEL, PIXEL, h - PIXEL)
    if edge ~= nil then
        love.graphics.setColor(edge)
        love.graphics.setLineWidth(PIXEL)
        love.graphics.rectangle("line", x, y, w, h)
    end
end


local function cutRect(mode, x, y, w, h, corner)
    -- A rectangle with its corners cut off, the pixel art version of rounded corners
    local c = corner
    love.graphics.polygon(mode, x + c, y, x + w - c, y, x + w, y + c, x + w, y + h - c, x + w - c, y + h, x + c, y + h, x, y + h - c, x, y + c)
end


function Theme.panel(x, y, w, h, fill, edge, glowAmount)
    -- The look's frame, or with a fill a plain cut corner panel with an edge(cards and messages)
    -- glowAmount(0-1) adds a soft glow around it
    love.graphics.push("all")
    if fill == nil and edge == nil then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(frameFor(w, h, 0), math.floor(x) - OUT, math.floor(y) - OUT, 0, PIXEL, PIXEL)
        love.graphics.pop()
        return
    end
    if glowAmount ~= nil and glowAmount > 0 then
        for i = 3, 1, -1 do
            love.graphics.setColor(C.glow[1], C.glow[2], C.glow[3], 0.12 * glowAmount)
            love.graphics.setLineWidth(i * 3)
            cutRect("line", x, y, w, h, CORNER)
        end
    end
    love.graphics.setColor(fill or C.panel)
    cutRect("fill", x, y, w, h, CORNER)
    love.graphics.setLineWidth(2)
    love.graphics.setColor(edge or C.edge)
    cutRect("line", x, y, w, h, CORNER)
    love.graphics.pop()
end


-- Buttons of the custom drawn screens: a screen lays out {x, y, w, h, label} tables,
-- Theme.hovered and Theme.clicked check them in update and Theme.drawButton draws them, so both always agree
Theme.inputBlocked = false      -- A screen sets it while a dialog is open on top of it

function Theme.hovered(button)
    -- Not while the mouse is over a Slab window(a dialog on top of the screen)
    local mx, my = love.mouse.getPosition()
    return not button.disabled and not Theme.inputBlocked and Slab.IsVoidHovered()
        and mx >= button.x and mx <= button.x + button.w and my >= button.y and my <= button.y + button.h
end


function Theme.clicked(button)
    if Theme.hovered(button) and Slab.IsMouseClicked(1) then
        Sound.ui("click")
        return true
    end
    return false
end


function Theme.drawButton(button)
    -- A panel with a pixel font label, it lights up under the mouse
    local hovered = Theme.hovered(button)
    local pressed = hovered and love.mouse.isDown(1)
    local fill = pressed and C.buttonPressed or hovered and C.buttonHover or C.button
    local edge = hovered and C.glow or C.buttonEdge
    if button.danger then
        edge = hovered and C.danger or {C.danger[1], C.danger[2], C.danger[3], 0.55}
    end
    Theme.panel(button.x, button.y, button.w, button.h, fill, edge, hovered and 1 or 0)

    local scale = button.small and BUTTON_SMALL_TEXT_SCALE or BUTTON_TEXT_SCALE
    local textColor = button.disabled and C.buttonDim or hovered and C.titleText or C.buttonText
    local ty = button.y + (button.h - PixelFont.capHeight(scale)) / 2
    -- One pixel shadow under the label
    love.graphics.setColor(0, 0, 0, 0.5)
    PixelFont.print(button.label, button.x + button.w / 2, ty + scale, scale, "center")
    love.graphics.setColor(textColor)
    PixelFont.print(button.label, button.x + button.w / 2, ty, scale, "center")
    love.graphics.setColor(1, 1, 1, 1)
end


function Theme.title(text, x, y, scale)
    -- Big pixel title with a drop shadow over the sky, centered on x
    love.graphics.setColor(C.bannerShadow)
    PixelFont.print(text, x + scale, y + scale, scale, "center")
    love.graphics.setColor(C.banner)
    PixelFont.print(text, x, y, scale, "center")
    love.graphics.setColor(1, 1, 1, 1)
end

return Theme
