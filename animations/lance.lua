-- A lance that can stretch(see entities/castleKnights): the grip and the head keep their size, the shaft between them is
-- as long as it takes. creatures/lance.png is the whole lance pointing right: GRIP, then SHAFT, then the head
local Lance = {}

local GRIP, SHAFT = 32, 32      -- Art pixels, the head is the rest
local HAND = 26                 -- The pixel held in the hand
local sheet, quads = nil, nil


function Lance.draw(x, y, side, pitch, length)
    -- Held at x, y, pointing to a side(1 right, -1 left) and pitch radians down from level, length from hand to tip
    if sheet == nil then
        sheet = artImage(findArt("creatures/lance.png") or ART_FOLDER .. "creatures/lance.png")
        local w, h = sheet:getDimensions()
        quads = {grip = love.graphics.newQuad(0, 0, GRIP, h, w, h), shaft = love.graphics.newQuad(GRIP, 0, SHAFT, h, w, h),
            head = love.graphics.newQuad(GRIP + SHAFT, 0, w - GRIP - SHAFT, h, w, h)}
    end
    local w, h = sheet:getDimensions()
    local head = w - GRIP - SHAFT
    local stretch = math.max(0, length / ART_SCREEN - (GRIP - HAND) - head)
    love.graphics.push("all")
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.translate(x, y)
    love.graphics.scale(side * ART_SCREEN, ART_SCREEN)
    love.graphics.rotate(pitch)
    love.graphics.draw(sheet, quads.grip, -HAND, -h / 2)
    love.graphics.draw(sheet, quads.shaft, GRIP - HAND, -h / 2, 0, stretch / SHAFT, 1)
    love.graphics.draw(sheet, quads.head, GRIP - HAND + stretch, -h / 2)
    love.graphics.pop()
end

return Lance
