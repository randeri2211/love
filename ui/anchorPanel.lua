local Slab = require "libraries.Slab"
local Simulation = require "world_utils.simulation"
local ManaNetwork = require "world_utils.manaNetwork"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- The Chunk Anchor screen, shown in the middle while an anchor is open(see CharacterScreen)
-- The chunks it keeps running as a small map, its radius in chunks, what it costs and whether its network can pay
local AnchorPanel = {}

local W, H = 600, 300
local MAP = 200             -- The small map of its chunks

-- Colors
local HINT_COLOR = Theme.COLORS.textDim
local MANA_TEXT = Theme.COLORS.magic
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad


function AnchorPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.sheet = Sheet:new("AnchorPage")
    return panel
end


function AnchorPanel:size()
    return W, H
end


local function drawMap(anchor, powered)
    -- The chunks around it, its own in the middle: lit ones keep running
    local reach = CHUNK_ANCHOR_MAX_RADIUS
    local cell = MAP / (reach * 2 + 1)
    for dx = -reach, reach do
        for dy = -reach, reach do
            local own = dx == 0 and dy == 0
            local kept = math.max(math.abs(dx), math.abs(dy)) <= anchor.anchorRadius
            local x, y = (dx + reach) * cell, (dy + reach) * cell
            Theme.slot(x + 2, y + 2, cell - 4, cell - 4)
            if kept then
                local color = (own or powered) and GOOD_COLOR or BAD_COLOR
                love.graphics.setColor(color[1], color[2], color[3], own and 0.7 or 0.35)
                love.graphics.rectangle("fill", x + 5, y + 5, cell - 10, cell - 10)
            end
        end
    end
end


function AnchorPanel:update(x, y, windowW, windowH, anchor)
    Slab.BeginWindow("ChunkAnchor", {
        Title = "Chunk Anchor", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        local powered = Simulation.isPowered(anchor)
        local side = 2 * anchor.anchorRadius + 1
        sheet:begin(w, h)
        drawMap(anchor, powered)
        sheet:text(string.format("%d x %d chunks", side, side), 0, MAP + 8, HINT_COLOR, "center", MAP)

        local left = MAP + 28
        w = w - left
        local top = sheet:wrapped("Keeps the chunks around it running while you are away", left, 0, w)
        local step = sheet:pick("Radius " .. anchor.anchorRadius, left, top + 6, w)
        anchor.anchorRadius = math.max(0, math.min(CHUNK_ANCHOR_MAX_RADIUS, anchor.anchorRadius + step))
        top = sheet:heading("Mana", left, top + 42, w)
        top = sheet:row("Costs", string.format("%.1f a second", Simulation.anchorCost(anchor)), left, top, w, MANA_TEXT)
        local total = 0
        for i, battery in ipairs(ManaNetwork.batteriesOf(anchor)) do
            total = total + battery.mana
        end
        top = sheet:row("Its network", math.floor(total), left, top, w, MANA_TEXT)
        top = sheet:wrapped(powered and "Running" or ManaNetwork.isOn(anchor) and "No mana: only its own chunk runs" or "Needs your Mana Controller: only its own chunk runs", left, top, w, powered and GOOD_COLOR or BAD_COLOR)
        sheet:wrapped("The minimap (" .. MINIMAP_KEY:upper() .. ") shows the chunks that keep running", left, top + 6, w, HINT_COLOR)
        sheet:finish()
    Slab.EndWindow()
end

return AnchorPanel
