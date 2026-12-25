local Sheet = require "ui.sheet"
local Sound = require "world_utils.sound"
local Theme = require "ui.theme"

-- The settings on a page(see ui/sheet), in the pause menu and the controls screen(which the main menu opens too)
local SettingsRows = {}

local LABEL_W = 80
local ROW_H = 32


function SettingsRows.draw(sheet, x, y, w)
    -- The sound volume, the look of the windows and the mute, returns the y under them
    sheet:text("Sound", x, y + 4)
    local step = sheet:pick(Sound.volume > 0 and string.format("%d%%", math.floor(Sound.volume * 100 + 0.5)) or "Off", x + LABEL_W, y, w - LABEL_W)
    if step ~= 0 then
        Sound.setVolume(Sound.volume + 0.1 * step)
    end
    y = y + ROW_H
    sheet:text("Look", x, y + 4)
    step = sheet:pick(Theme.look.title, x + LABEL_W, y, w - LABEL_W)
    if step ~= 0 then
        Theme.pick(step)
    end
    y = y + ROW_H
    if sheet:check("Mute in background", Sound.muteUnfocused, x, y) then
        Sound.setMuteUnfocused(not Sound.muteUnfocused)
    end
    return y + Sheet.LINE
end

return SettingsRows
