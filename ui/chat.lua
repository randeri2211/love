local Slab = require "libraries.Slab"
local Net = require "network.net"
local PixelFont = require "ui.pixelFont"

-- Chat in a shared world(see docs/multiplayer-network.md, milestone 3): CHAT_KEY opens a line to type in, Enter sends
-- it, Escape closes it. A joined computer sends what it typed to the host, the host puts the sender's name on it(never
-- the name a message says) and tells everyone, itself included. The last lines show above the hotbar and fade, all of
-- them while the line is open
local Chat = {}

Chat.open = false
Chat.MAX_LENGTH = 120
local LINES = 8             -- Lines kept
local SHOWN_FOR = 10        -- Seconds a line stays before it fades
local FADE = 2
local SCALE = 2
local BOX_W = 520

local lines = {}            -- {name, text, at}
local text = ""
local focus = false         -- The box takes the keyboard on its first frame, the Enter that opened it doesnt send it


function Chat.clean(said)
    -- What a line may hold: printable characters only, no longer than MAX_LENGTH, nil when nothing is left
    if type(said) ~= "string" then
        return nil
    end
    said = said:gsub("%c", " "):gsub("^%s+", ""):gsub("%s+$", "")
    said = said:sub(1, Chat.MAX_LENGTH)
    return said ~= "" and said or nil
end


function Chat.add(name, said)
    table.insert(lines, {name = name, text = said, at = love.timer.getTime()})
    while #lines > LINES do
        table.remove(lines, 1)
    end
end


function Chat.lines()
    return lines
end


function Chat.say(said)
    -- This computer's player says something: a joined computer asks the host, the host tells everyone
    said = Chat.clean(said)
    if said == nil then
        return
    end
    if Net.role == "client" then
        Net.toHost({type = "say", text = said})
    elseif Net.role == "host" then
        Net.broadcast({type = "chat", name = Net.name, text = said})
        Chat.add(Net.name, said)
    end
end


Net.on("say", function(message, peer)
    -- The host: a joined player said something, under the name it joined with
    local name = Net.nameOf(peer)
    local said = Chat.clean(message.text)
    if Net.role ~= "host" or name == nil or said == nil then
        return
    end
    Net.broadcast({type = "chat", name = name, text = said})
    Chat.add(name, said)
    if Chat.onLine ~= nil then
        Chat.onLine(name, said)
    end
end)

Net.on("chat", function(message)
    local said = Chat.clean(message.text)
    if Net.role == "client" and type(message.name) == "string" and said ~= nil then
        Chat.add(message.name, said)
    end
end)

Net.onStop(function()
    lines, text, Chat.open = {}, "", false
end)


function Chat.toggle()
    -- CHAT_KEY: opens the line, only in a shared world
    if Net.role == "offline" or Chat.open then
        return
    end
    Chat.open, text, focus = true, "", true
end


function Chat.close()
    Chat.open = false
    Slab.SetInputFocus(nil)
end


function Chat.update()
    -- The line to type in, a Slab window above the hotbar
    if not Chat.open then
        return
    end
    if Net.role == "offline" then
        Chat.close()
        return
    end
    local w, h = love.graphics.getDimensions()
    Slab.BeginWindow("ChatLine", {
        Title = "", X = 20, Y = h - 150, W = BOX_W, H = 40,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local opening = focus
        if focus then
            Slab.SetInputFocus("ChatInput")
            focus = false
        end
        -- Enter gives the line(ReturnOnText false: it says so once, when typing is done)
        if Slab.Input("ChatInput", {Text = text, ReturnOnText = false, W = BOX_W - 20}) and not opening then
            text = Slab.GetInputText()
            if love.keyboard.isDown("return", "kpenter") then
                Chat.say(text)
                Chat.close()
            end
        end
    Slab.EndWindow()
end


function Chat.draw()
    -- The last lines above the line to type in, newest at the bottom
    if #lines == 0 then
        return
    end
    local h = love.graphics.getHeight()
    local now = love.timer.getTime()
    local lineH = PixelFont.height(SCALE) + 6
    local y = h - 160 - lineH
    for i = #lines, 1, -1 do
        local line = lines[i]
        local alpha = Chat.open and 1 or math.max(0, math.min(1, (line.at + SHOWN_FOR - now) / FADE))
        if alpha > 0 then
            local label = line.name .. ": " .. line.text
            love.graphics.setColor(0, 0, 0, 0.5 * alpha)
            love.graphics.rectangle("fill", 16, y - 2, PixelFont.width(label, SCALE) + 12, lineH)
            love.graphics.setColor(1, 1, 1, alpha)
            PixelFont.print(label, 22, y, SCALE)
        end
        y = y - lineH
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return Chat
