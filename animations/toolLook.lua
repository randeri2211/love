local ToolSprites = require "animations.toolSprites"

-- How a wand or staff looks, put together from its parts' sprites(see toolSprites): the rod, with the core and the
-- second core at the rod's sockets and the mote circling them. Used in the hands(see Humanoid.heldOf and
-- Humanoid.updateHeld, where the mote goes around) and for its icon(drawIcon, the mote held still)
-- Off hand items(a focus, tome or shield) are one sprite from the same sheet, in the hand and as an icon(see offHand)
local ToolLook = {}

ToolLook.SCALE = TILE_SIZE / ToolSprites.PIXELS    -- Screen pixels per sprite pixel, the sprites are 32 to a tile

local sprites = ToolSprites.pack()
local sheet = nil       -- The sheet image, loaded the first time a tool is shown
local icons = {}        -- Icons already drawn, by the parts they show(see drawIcon)
local quads = {}        -- Sprite quads by name, made the first time an off hand icon is drawn


ToolLook.HOLE = 1.5     -- Sprite pixels a core is bigger than the hole it sits in, all round(see carve)
ToolLook.RIM = 1.5      -- Sprite pixels of shadow around a hole, the rod's edge that holds the core


local function carve(data)
    -- Every rod with a hole where each core sits, a little smaller than the core and with a shadowed rim, so a core
    -- drawn behind the rod shows through it like a set stone(see ToolLook.pieces). Done on the sheet as it is read,
    -- so every art set gets the holes without drawing them
    local radius = ToolSprites.KINDS.core.w * ToolSprites.DETAIL / 2 - ToolLook.HOLE
    for name, s in pairs(sprites) do
        for _, key in ipairs({"core", "core2"}) do
            local at = s.sockets and s.sockets[key]
            if at ~= nil then
                local cx, cy = at[1], at[2]
                local reach = math.ceil(radius + ToolLook.RIM)
                for y = math.max(0, math.floor(cy - reach)), math.min(s.h - 1, math.ceil(cy + reach)) do
                    for x = math.max(0, math.floor(cx - reach)), math.min(s.w - 1, math.ceil(cx + reach)) do
                        local d = math.sqrt((x + 0.5 - cx) ^ 2 + (y + 0.5 - cy) ^ 2)
                        local r, g, b, a = data:getPixel(s.x + x, s.y + y)
                        if d < radius then
                            data:setPixel(s.x + x, s.y + y, 0, 0, 0, 0)
                        elseif d < radius + ToolLook.RIM and a > 0 then
                            data:setPixel(s.x + x, s.y + y, r * 0.45, g * 0.45, b * 0.45, a)
                        end
                    end
                end
            end
        end
    end
end


local function ownSprites(data, sheetPath)
    -- A sprite can be a file of its own, tools/<sprite name>.png(WoodenCore.png) in the art set, a mod's art or the
    -- 32 pixel art(see findArt): it is drawn over its place on the sheet, so one part is edited or added without the
    -- packed sheet. A file bigger than its place is cut to it, from the top left
    -- The 32 pixel art's files only go over its own sheet, an art set with a tools.png of its own keeps its sprites
    local own32 = sheetPath == "assets/art32/tools.png"
    for name, s in pairs(sprites) do
        local path = findArt("tools/" .. name .. ".png")
        if path ~= nil and not own32 and path:sub(1, #"assets/art32/") == "assets/art32/" then
            path = nil
        end
        if path ~= nil then
            local picture = love.image.newImageData(path)
            local pw, ph = picture:getDimensions()
            for y = 0, s.h - 1 do
                for x = 0, s.w - 1 do
                    if x < pw and y < ph then
                        data:setPixel(s.x + x, s.y + y, picture:getPixel(x, y))
                    else
                        data:setPixel(s.x + x, s.y + y, 0, 0, 0, 0)
                    end
                end
            end
        end
    end
end


function ToolLook.image()
    -- The art set's tools.png, or the current art's when the set has none(the 16 pixel art has none), with the
    -- sprites that are files of their own drawn over it(see ownSprites) and the rods' core holes cut(see carve)
    if sheet == nil then
        local path = ART_FOLDER .. "tools.png"
        if love.filesystem.getInfo(path) == nil then
            path = "assets/art32/tools.png"
        end
        sheet = artImage(path, function(data)
            ownSprites(data, path)
            carve(data)
        end)
    end
    return sheet
end


function ToolLook.sprite(name)
    return sprites[name]
end


local WHITE = {1, 1, 1}     -- No tint, shared(tints are only read, never changed)


local function spriteOf(partName)
    -- The part's own sprite untinted, or the plain sprite of its kind in the part's color
    if sprites[partName] ~= nil then
        return partName, WHITE
    end
    local item = partName and ITEM_REGISTRY[partName]
    local part = item and item.part
    if part ~= nil and sprites[part.kind] ~= nil then
        return part.kind, part.tint or WHITE
    end
    return nil
end



ToolLook.ORBIT_SPEED = 2.5          -- Radians a second a mote goes around its orbit
ToolLook.ORBIT_REST = math.pi * 0.7     -- Where on its orbit a mote is drawn still(a wand being built): in front, above
ToolLook.ORBIT_TILT = 0.3           -- How much of its along reach the ring leans toward the head as it comes round the front


function ToolLook.orbit(piece, angle)
    -- Where a mote is at angle on its orbit, in sprite pixels from the grip like piece.x and piece.y, and whether it
    -- is in front of the rod. The orbit is a ring around the rod, at right angles to it, seen from the side: the mote
    -- goes over the rod in front of it and back under it behind, the ring tilted a little so it reads as one
    local o = piece.orbit
    local front = math.sin(angle) > 0
    return o.x + o.along * ToolLook.ORBIT_TILT * math.sin(angle), o.y + o.across * math.cos(angle), front
end


function ToolLook.pieces(stack)
    -- The sprites of a tool stack in drawing order: {sprite, x, y, tint}, x and y in sprite pixels from the grip
    -- (x along the tool toward its head, y across it): the cores, the rod, the mote(orbit is set on it). nil for a
    -- stack that isnt a whole tool
    local item = stack and ITEM_REGISTRY[stack.item]
    local parts = stack and type(stack.data) == "table" and stack.data.parts
    -- item.sockets: which socket of the rod each part slot goes in(see Tools.KINDS)
    if item == nil or item.sockets == nil or type(parts) ~= "table" then
        return nil
    end
    local rodName, rodTint = spriteOf(parts[1])
    if rodName == nil then
        return nil
    end
    local rod = sprites[rodName]
    -- Cores first, the rod over them shows them through its holes(see carve), then the mote
    local pieces = {}
    local mote = nil
    for i = 2, #item.sockets do
        local socket = item.sockets[i]
        local name, tint = spriteOf(parts[i])
        local at = rod.sockets[socket]
        if name ~= nil and at ~= nil then
            local piece = {sprite = name, x = at[1] - rod.anchor[1], y = at[2] - rod.anchor[2], tint = tint}
            if socket == "orbit" then
                -- A mote: orbit is its ring around the socket, it is placed at rest until something moves it
                piece.orbit = {x = piece.x, y = piece.y, along = rod.orbit[1], across = rod.orbit[2]}
                piece.x, piece.y = ToolLook.orbit(piece, ToolLook.ORBIT_REST)
                mote = piece
            else
                table.insert(pieces, piece)
            end
        end
    end
    table.insert(pieces, {sprite = rodName, x = 0, y = 0, tint = rodTint})
    table.insert(pieces, mote)
    return pieces
end


local function bounds(pieces)
    -- The box around every piece, in sprite pixels from the grip
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for i, p in ipairs(pieces) do
        local s = sprites[p.sprite]
        local left, top = p.x - s.anchor[1], p.y - s.anchor[2]
        minX, minY = math.min(minX, left), math.min(minY, top)
        maxX, maxY = math.max(maxX, left + s.w), math.max(maxY, top + s.h)
    end
    return minX, minY, maxX, maxY
end


local function drawPieces(pieces, x, y)
    -- Every piece with the grip at x, y, pointing right, one screen pixel a sprite pixel
    local image = ToolLook.image()
    local r, g, b, a = love.graphics.getColor()
    for i, p in ipairs(pieces) do
        local s = sprites[p.sprite]
        s.quad = s.quad or love.graphics.newQuad(s.x, s.y, s.w, s.h, image:getDimensions())
        love.graphics.setColor(r * p.tint[1], g * p.tint[2], b * p.tint[3], a)
        love.graphics.draw(image, s.quad, x + p.x, y + p.y, 0, 1, 1, s.anchor[1], s.anchor[2])
    end
    love.graphics.setColor(r, g, b, a)
end


local function splitMote(pieces)
    -- The pieces without the mote, and the mote(nil for a tool without one)
    local base, mote = {}, nil
    for i, p in ipairs(pieces) do
        if p.orbit ~= nil then
            mote = p
        else
            table.insert(base, p)
        end
    end
    return base, mote
end


local function iconCanvas(stack, pieces)
    -- The tool without its mote drawn once, turned to point up and right, at one canvas pixel a sprite pixel so it
    -- stays pixel art. The box is big enough for the mote anywhere on its orbit, it is drawn over it live(see drawIcon)
    -- Returns the canvas and the middle of the box, in sprite pixels from the grip
    local key = stack.item .. ":" .. table.concat(stack.data.parts, ",")
    if icons[key] == nil then
        local base, mote = splitMote(pieces)
        local all = {}
        for i, p in ipairs(base) do
            table.insert(all, p)
        end
        if mote ~= nil then
            for i = 0, 3 do
                local mx, my = ToolLook.orbit(mote, i * math.pi / 2)
                table.insert(all, {sprite = mote.sprite, x = mx, y = my})
            end
        end
        local minX, minY, maxX, maxY = bounds(all)
        local size = math.ceil((maxX - minX + maxY - minY) * math.sqrt(0.5)) + 2
        local cx, cy = (minX + maxX) / 2, (minY + maxY) / 2
        local canvas = love.graphics.newCanvas(size, size)
        canvas:setFilter("nearest", "nearest")
        love.graphics.push("all")
        love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.origin()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.translate(size / 2, size / 2)
        love.graphics.rotate(-math.pi / 4)
        drawPieces(base, -cx, -cy)
        love.graphics.pop()
        icons[key] = {canvas = canvas, cx = cx, cy = cy}
    end
    return icons[key]
end


local byData = setmetatable({}, {__mode = "k"})     -- A stack's icon by its data table, so drawing it every frame makes no garbage

local function iconOf(stack)
    -- The icon of a tool stack(iconCanvas) with its own mote to move, false when it isnt a whole tool. Kept by the
    -- stack's data(a tool's parts dont change once it is built), gone when the stack is
    local icon = byData[stack.data]
    if icon == nil then
        local pieces = ToolLook.pieces(stack)
        if pieces == nil then
            icon = false
        else
            local _, mote = splitMote(pieces)
            local shared = iconCanvas(stack, pieces)
            icon = {canvas = shared.canvas, cx = shared.cx, cy = shared.cy, mote = mote, moteList = {mote}}
        end
        byData[stack.data] = icon
    end
    return icon
end


local function drawMote(icon, x, y, k)
    -- The mote where it is now, turned and scaled like the icon canvas so it stays on its orbit
    local w = icon.canvas:getWidth()
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.scale(k, k)
    love.graphics.translate(w / 2, w / 2)
    love.graphics.rotate(-math.pi / 4)
    drawPieces(icon.moteList, -icon.cx, -icon.cy)
    love.graphics.pop()
end


function ToolLook.drawIcon(stack, x, y, size)
    -- The tool's own parts as its icon in a size x size square, its mote going round the rod like in the hand
    -- (behind it for half its turn), false when the stack isnt a whole tool
    local icon = iconOf(stack)
    if not icon then
        return false
    end
    local k = size / icon.canvas:getWidth()
    local mote = icon.mote
    local front = true
    if mote ~= nil then
        mote.x, mote.y, front = ToolLook.orbit(mote, love.timer.getTime() * ToolLook.ORBIT_SPEED)
        if not front then
            drawMote(icon, x, y, k)
        end
    end
    love.graphics.draw(icon.canvas, x, y, 0, k, k)
    if mote ~= nil and front then
        drawMote(icon, x, y, k)
    end
    return true
end


local function ownOrPlain(name, kind, tint)
    -- A sprite and its color: the item's own sprite untinted, or the plain one of its kind in the item's color
    if sprites[name] ~= nil then
        return {sprite = name, tint = WHITE}
    end
    return {sprite = kind, tint = tint or WHITE}
end


function ToolLook.offHand(name)
    -- An off hand item's picture for Humanoid.setHeld: {sprite, tint, upright, alt}, alt the pictures a pose can ask
    -- for instead({tomeClosed = {sprite, tint}}, see HELD_POSES), nil when it isnt an off hand item
    local item = ITEM_REGISTRY[name]
    local kind = item and item.offHand and item.offHand:lower()     -- "focus", "tome", "shield"
    if kind == nil or sprites[kind] == nil then
        return nil
    end
    local piece = ownOrPlain(name, kind, item.tint)
    piece.upright, piece.alt = true, {}
    if sprites[kind .. "Closed"] ~= nil then
        piece.alt[kind .. "Closed"] = ownOrPlain(name .. "Closed", kind .. "Closed", item.tint)
    end
    return piece
end


local function drawSprite(name, tint, x, y, size, whole)
    -- One sprite of the sheet centered in a size x size square, as big as fits(whole: at a whole number scale, so a
    -- small sprite keeps every pixel the same size)
    local s = sprites[name]
    local image = ToolLook.image()
    if quads[name] == nil then
        quads[name] = love.graphics.newQuad(s.x, s.y, s.w, s.h, image:getDimensions())
    end
    local k = size * 0.9 / math.max(s.w, s.h)
    if whole and k >= 1 then
        k = math.floor(k)
    end
    local r, g, b, a = love.graphics.getColor()
    love.graphics.setColor(r * tint[1], g * tint[2], b * tint[3], a)
    love.graphics.draw(image, quads[name], math.floor(x + (size - s.w * k) / 2), math.floor(y + (size - s.h * k) / 2), 0, k, k)
    love.graphics.setColor(r, g, b, a)
end


local offHandIcons = {}     -- The picture each off hand item's icon shows, false when it has none, by item name

function ToolLook.drawOffHandIcon(name, x, y, size)
    -- An off hand item's sprite as its icon, as big as fits a size x size square(a tome shut), false when it has none
    local shown = offHandIcons[name]
    if shown == nil then
        local piece = ToolLook.offHand(name)
        shown = piece ~= nil and (piece.alt.tomeClosed or piece) or false
        offHandIcons[name] = shown
    end
    if not shown then
        return false
    end
    drawSprite(shown.sprite, shown.tint, x, y, size)
    return true
end


function ToolLook.drawPartIcon(name, x, y, size)
    -- A wand part's sprite as its icon(a core, item.spriteIcon), its own or the plain one in its color(see spriteOf),
    -- false when it has none
    local sprite, tint = spriteOf(name)
    if sprite == nil then
        return false
    end
    drawSprite(sprite, tint, x, y, size, true)
    return true
end

return ToolLook
