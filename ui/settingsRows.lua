local Sheet = require "ui.sheet"
local Sound = require "world_utils.sound"
local Music = require "world_utils.music"
local Theme = require "ui.theme"
local Goals = require "ui.goals"

-- The settings on a page(see ui/sheet), in the pause menu and the controls screen(which the main menu opens too)
local SettingsRows = {}

local LABEL_W = 80
local ROW_H = 32


local function volumeRow(sheet, label, volume, set, x, y, w)
    sheet:text(label, x, y + 4)
    local step = sheet:pick(volume > 0 and string.format("%d%%", math.floor(volume * 100 + 0.5)) or "Off", x + LABEL_W, y, w - LABEL_W)
    if step ~= 0 then
        set(volume + 0.1 * step)
    end
    return y + ROW_H
end


function SettingsRows.draw(sheet, x, y, w)
    -- The sound and music volumes, the look of the windows, the mute and the first steps, returns the y under them
    y = volumeRow(sheet, "Sound", Sound.volume, Sound.setVolume, x, y, w)
    y = volumeRow(sheet, "Music", Music.volume, Music.setVolume, x, y, w)
    sheet:text("Look", x, y + 4)
    local step = sheet:pick(Theme.look.title, x + LABEL_W, y, w - LABEL_W)
    if step ~= 0 then
        Theme.pick(step)
    end
    y = y + ROW_H
    if sheet:check("Mute in background", Sound.muteUnfocused, x, y) then
        Sound.setMuteUnfocused(not Sound.muteUnfocused)
    end
    y = y + Sheet.LINE + 4
    if sheet:check("Show first steps", Goals.shown, x, y) then
        Goals.setShown(not Goals.shown)
    end
    return y + Sheet.LINE
end

return SettingsRows
