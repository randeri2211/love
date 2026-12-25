-- What the player set for every world: the sound(see world_utils/sound) and the look of the windows(see ui/theme)
-- Kept in SETTINGS_FILE next to the saves folder, a value nobody knows anymore stays as it is
local Settings = {}


function Settings.load()
    -- Every saved value, an empty table before anything was set
    local saved = readData(SETTINGS_FILE)
    return type(saved) == "table" and saved or {}
end


function Settings.save(values)
    -- Changes the given values and leaves the others
    local saved = Settings.load()
    for key, value in pairs(values) do
        saved[key] = value
    end
    writeData(SETTINGS_FILE, saved)
end


return Settings
