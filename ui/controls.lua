local Slab = require "libraries.Slab"
local Volume = require "ui.volume"

-- The controls screen(CONTROLS_KEY, and a button on the main menu and the pause menu)
-- Every key comes from keys.lua, so changing a key there changes this screen too
local Controls = {}

local WINDOW_W, WINDOW_H = 900, 712   -- Slab splits the columns evenly, so each description gets half
local SECTION_COLOR = {0.75, 0.65, 1, 1}
local KEY_COLOR = {1, 0.9, 0.55, 1}
local HINT_COLOR = {0.7, 0.7, 0.8, 1}

-- Names for keys whose LOVE name isnt what is printed on the key
local KEY_NAMES = {space = "Space", tab = "Tab", escape = "Esc", lshift = "Shift", lctrl = "Ctrl", ["return"] = "Enter"}
local MOUSE_NAMES = {"Left mouse", "Right mouse", "Middle mouse"}


local function keyName(key)
    if KEY_NAMES[key] ~= nil then
        return KEY_NAMES[key]
    end
    return key:upper()
end


function Controls.sections()
    -- The screen's text as sections of {keys, what they do}
    local move = keyName(LEFT_KEY) .. " / " .. keyName(RIGHT_KEY)
    local aim = keyName(AIM_UP_KEY) .. " " .. keyName(LEFT_KEY) .. " " .. keyName(AIM_DOWN_KEY) .. " " .. keyName(RIGHT_KEY)
    return {
        {title = "Moving", rows = {
            {move, "Walk"},
            {keyName(JUMP_KEY), "Jump"},
            {keyName(AIM_DOWN_KEY), "Drop through a platform"},
            {keyName(AIM_UP_KEY) .. " / " .. keyName(AIM_DOWN_KEY), "Up and down in a lift"},
        }},
        {title = "Magic", rows = {
            {MOUSE_NAMES[CAST_BUTTON], "Cast the selected spell"},
            {"Shift + 1-0 / wheel", "Pick a spell"},
            {aim, "Aim spells set to aim with keys"},
            {keyName(SPELL_EDITOR_KEY), "Spell editor: draw runes into spells"},
            {keyName(GRIMOIRE_KEY), "Grimoire: every rune you know"},
        }},
        {title = "Items and the world", rows = {
            {"1-0 / wheel", "Pick a hotbar slot"},
            {MOUSE_NAMES[PLACE_BUTTON], "Place a block, or read a scroll"},
            {keyName(INTERACT_KEY), "Use chests, tables and stations"},
            {"Shift + " .. keyName(INTERACT_KEY), "Pick up a station or battery"},
            {keyName(CHARACTER_KEY), "Character and inventory"},
            {"Shift + click", "Send a stack to a chest, station, gear or hotbar"},
            {"Ctrl + click", "Lock an inventory slot"},
            {keyName(MINIMAP_KEY), "Map"},
        }},
        {title = "Game", rows = {
            {keyName(EXIT_KEY), "Close a window, or the pause menu"},
            {keyName(PAUSE_KEY), "Pause"},
            {keyName(SAVE_KEY), "Quick save"},
            {keyName(LOAD_KEY), "Load the last save"},
            {keyName(CONTROLS_KEY), "This screen"},
            {keyName(CHAT_KEY), "Chat, in a shared world"},
            {keyName(PLAYER_LIST_KEY) .. " (hold)", "Who is playing, in a shared world"},
        }},
    }
end


function Controls.window(onClose)
    -- Draws the window in the middle of the screen, onClose runs when its Close button is pressed
    local w, h = love.graphics.getDimensions()
    Slab.BeginWindow("Controls", {
        Title = "Controls",
        AllowMove = false,
        AllowResize = false,
        AutoSizeWindow = false,
        ShowMinimize = false,
        NoSavedSettings = true,
        X = w / 2 - WINDOW_W / 2,
        Y = h / 2 - WINDOW_H / 2,
        W = WINDOW_W,
        H = WINDOW_H,
    })
        for i, section in ipairs(Controls.sections()) do
            if i > 1 then
                Slab.NewLine()
            end
            Slab.Text(section.title, {Color = SECTION_COLOR})
            Slab.BeginLayout("Controls" .. i, {Columns = 2})
                for _, row in ipairs(section.rows) do
                    Slab.SetLayoutColumn(1)
                    Slab.Text(row[1], {Color = KEY_COLOR})
                    Slab.SetLayoutColumn(2)
                    Slab.Text(row[2])
                end
            Slab.EndLayout()
        end
        Slab.NewLine()
        Slab.Text("Spells with the Dig rune break blocks, that is how you mine.", {Color = HINT_COLOR})
        Slab.NewLine()
        Volume.row()
        Slab.SameLine({Pad = 24})
        Volume.backgroundRow()
        Slab.SameLine({Pad = 24})
        if Slab.Button("Close") then
            onClose()
        end
    Slab.EndWindow()
end

return Controls
