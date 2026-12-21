-- Short words over the world that rise and fade(a shield's "Blocked", see Player:damage)
-- Updated with the world and drawn after the light(see main.lua), so the dark doesnt hide them
local PixelFont = require "ui.pixelFont"

local Popups = {}

local list = {}
Popups.onAdd = nil      -- Called with every popup added(the host tells the other computers, see network/spellSync)


function Popups.add(text, x, y, color)
    -- A word centered on a love point, it rises POPUP_RISE a second for POPUP_TIME seconds
    table.insert(list, {text = text, x = x, y = y, color = color or {1, 1, 1}, age = 0})
    if Popups.onAdd ~= nil then
        Popups.onAdd(text, x, y, color)
    end
end


function Popups.update(dt)
    for i = #list, 1, -1 do
        local popup = list[i]
        popup.age = popup.age + dt
        popup.y = popup.y - POPUP_RISE * dt
        if popup.age >= POPUP_TIME then
            table.remove(list, i)
        end
    end
end


function Popups.draw()
    -- In world space, inside the camera, fading out over its last half
    love.graphics.push("all")
    for i, popup in ipairs(list) do
        local fade = math.min(1, 2 * (1 - popup.age / POPUP_TIME))
        local c = popup.color
        love.graphics.setColor(0, 0, 0, 0.6 * fade)        -- A shadow keeps it readable on bright ground
        PixelFont.print(popup.text, math.floor(popup.x) + 1, math.floor(popup.y) + 1, POPUP_SCALE, "center")
        love.graphics.setColor(c[1], c[2], c[3], fade)
        PixelFont.print(popup.text, math.floor(popup.x), math.floor(popup.y), POPUP_SCALE, "center")
    end
    love.graphics.pop()
end


return Popups
