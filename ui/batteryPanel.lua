local Slab = require "libraries.Slab"
local ManaShader = require "world_utils.manaShader"
local ManaNetwork = require "world_utils.manaNetwork"
local Sheet = require "ui.sheet"
local Theme = require "ui.theme"

-- The mana battery screen, shown in the middle while a battery is open(see CharacterScreen)
-- A tank of the mana effect shows how full it is, next to it what its network holds and the Feed the player setting
local BatteryPanel = {}

-- Layout
local W, H = 620, 340
local TANK_W, TANK_H = 130, 300

-- Colors
local TANK_BACK = {0.05, 0.06, 0.13, 1}
local TANK_EDGE = Theme.COLORS.inputEdge
local HINT_COLOR = Theme.COLORS.textDim
local MANA_TEXT = Theme.COLORS.magic


function BatteryPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.sheet = Sheet:new("BatteryPage")
    return panel
end


function BatteryPanel:drawTank(battery)
    -- The tank canvas: the battery's mana filling it
    if self.canvas == nil then
        self.canvas = love.graphics.newCanvas(TANK_W, TANK_H)
    end
    love.graphics.push("all")
    love.graphics.setCanvas(self.canvas)
    love.graphics.origin()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(TANK_BACK)
    love.graphics.rectangle("fill", 0, 0, TANK_W, TANK_H, 6)
    love.graphics.setColor(1, 1, 1, 1)
    ManaShader.fill(4, 4, TANK_W - 8, TANK_H - 8, battery:fillAmount())
    love.graphics.setColor(TANK_EDGE)
    love.graphics.setLineWidth(3)
    love.graphics.rectangle("line", 1.5, 1.5, TANK_W - 3, TANK_H - 3, 6)
    love.graphics.pop()
end


function BatteryPanel:size()
    return W, H
end


function BatteryPanel:update(x, y, windowW, windowH, battery)
    self:drawTank(battery)
    Slab.BeginWindow("ManaBattery", {
        Title = "Mana Battery", X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local sheet = self.sheet
        local w, h = Sheet.inner(windowW, windowH)
        sheet:begin(w, h)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(self.canvas, 0, 0)

        local left = TANK_W + 26
        w = w - left
        local top = sheet:heading("This battery", left, 0, w)
        top = sheet:row("Mana", string.format("%d / %d  (%d%%)", math.floor(battery.mana), MANA_BATTERY_CAPACITY,
            math.floor(battery:fillAmount() * 100)), left, top, w, MANA_TEXT)
        local ley = ManaNetwork.leyRate(battery)
        if ley > 0 then
            top = sheet:row("Ley lines", string.format("+%g a second", ley), left, top, w, MANA_TEXT)
        end

        -- The batteries of the player's network are one buffer
        local count, total, most = 0, 0, 0
        for i, b in ipairs(ManaNetwork.inReach()) do
            count = count + 1
            total, most = total + b.mana, most + ManaNetwork.capacityOf(b)
        end
        top = sheet:heading("Your network", left, top + 12, w)
        if not ManaNetwork.isOn(battery) then
            top = sheet:wrapped("Off: it needs your Mana Controller", left, top, w, Theme.COLORS.bad)
        end
        top = sheet:row("Batteries and controller", count, left, top, w)
        top = sheet:row("Mana", string.format("%d / %d", math.floor(total), most), left, top, w, MANA_TEXT)
        if sheet:check("Feed the player", battery.feedPlayer, left, top + 12) then
            battery.feedPlayer = not battery.feedPlayer
        end
        top = sheet:wrapped("Your spells use its mana first while you are on its network", left, top + 38, w, HINT_COLOR)
        sheet:wrapped("With full mana, your regen fills your network's batteries", left, top + 6, w, HINT_COLOR)
        sheet:finish()
    Slab.EndWindow()
end

return BatteryPanel
