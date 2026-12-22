local Slab = require "libraries.Slab"
local Sound = require "world_utils.sound"

-- The sound rows of the pause menu and the controls screen(which the main menu opens too)
local Volume = {}


function Volume.row()
    if Slab.Button("-", {W = 30}) then
        Sound.setVolume(Sound.volume - 0.1)
    end
    Slab.SameLine()
    Slab.Text(Sound.volume > 0 and string.format("Sound %d%%", math.floor(Sound.volume * 100 + 0.5)) or "Sound off")
    Slab.SameLine()
    if Slab.Button("+", {W = 30}) then
        Sound.setVolume(Sound.volume + 0.1)
    end
end


function Volume.backgroundRow()
    if Slab.CheckBox(Sound.muteUnfocused, "Mute in background") then
        Sound.setMuteUnfocused(not Sound.muteUnfocused)
    end
end


return Volume
