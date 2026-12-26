local Slab = require "libraries.Slab"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- The Remote Node screen, shown in the middle while one is open(see CharacterScreen)
-- Whether it reaches its owner's Mana Controller, how far that is and what it costs, as the host says(see blocks/remoteNode)
local RemotePanel = {}

local W, H = 460, 250


function RemotePanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.sheet = Sheet:new("RemotePage")
    return panel
end


function RemotePanel:size()
    return W, H
end


function RemotePanel:update(x, y, windowW, windowH, node)
    Slab.BeginWindow("RemoteNode", {
        Title = "Remote Node", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        sheet:begin(w, h)
        local text, good = node:stateText()
        local top = sheet:wrapped(text, 0, 0, w, good and Theme.COLORS.good or Theme.COLORS.bad)
        if node.remoteState == "on" or node.remoteState == "off" then
            top = sheet:row("Your controller", node.away .. " tiles away", 0, top + 6, w)
            top = sheet:row("Upkeep", string.format("%.1f mana a second", node.upkeep), 0, top, w, Theme.COLORS.magic)
        end
        if node.remoteState == "off" then
            top = sheet:wrapped(string.format("Comes back when the controller's side holds %d mana", math.ceil(node.upkeep * REMOTE_NODE_WAKE)),
                0, top, w, Theme.COLORS.textDim)
        end
        sheet:wrapped("Everything near it is part of your mana network, however far away. The further it is, the more mana that takes. A Chunk Anchor keeps things running here while you are away.",
            0, top + 10, w, Theme.COLORS.textDim)
        sheet:finish()
    Slab.EndWindow()
end

return RemotePanel
