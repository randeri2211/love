local Slab = require "libraries.Slab"
local Sheet = require "ui.sheet"
local SettingsRows = require "ui.settingsRows"
local Theme = require "ui.theme"

-- The controls screen(CONTROLS_KEY, and a button on the main menu and the pause menu)
-- Every key comes from keys.lua, so changing a key there changes this screen too
local Controls = {}

local WINDOW_W, WINDOW_H = 1200, 556
local KEYS_W = 210      -- Where what a key does starts in its column
local KEY_COLOR = Theme.COLORS.gold
local HINT_COLOR = Theme.COLORS.textDim
local page = Sheet:new("ControlsSheet")

-- Names for keys whose LOVE name isnt what is printed on the key
local KEY_NAMES = {space = "Space", tab = "Tab", escape = "Esc", lshift = "Shift", lctrl = "Ctrl", ["return"] = "Enter"}
local MOUSE_NAMES = {"Left mouse", "Right mouse", "Middle mouse"}


function Controls.keyName(key)
    -- What is printed on a key
    if KEY_NAMES[key] ~= nil then
        return KEY_NAMES[key]
    end
    return key:upper()
end

local keyName = Controls.keyName


function Controls.sections()
    -- The screen's text as sections of {keys, what they do}, column says on which side
    local move = keyName(LEFT_KEY) .. " / " .. keyName(RIGHT_KEY)
    local aim = keyName(AIM_UP_KEY) .. " " .. keyName(LEFT_KEY) .. " " .. keyName(AIM_DOWN_KEY) .. " " .. keyName(RIGHT_KEY)
    return {
        {title = "Moving", column = 1, rows = {
            {move, "Walk"},
            {keyName(JUMP_KEY), "Jump"},
            {keyName(AIM_DOWN_KEY), "Drop through a platform"},
            {keyName(AIM_UP_KEY) .. " / " .. keyName(AIM_DOWN_KEY), "Up and down in a lift"},
        }},
        {title = "Magic", column = 1, rows = {
            {MOUSE_NAMES[CAST_BUTTON], "Cast the selected spell"},
            {"Shift + 1-0 / wheel", "Pick a spell"},
            {aim, "Aim spells set to aim with keys"},
            {keyName(SPELL_EDITOR_KEY), "Spell editor: draw runes into spells"},
            {keyName(GRIMOIRE_KEY), "Grimoire: every rune you know"},
        }},
        {title = "Items and the world", column = 2, rows = {
            {"1-0 / wheel", "Pick a hotbar slot"},
            {MOUSE_NAMES[PLACE_BUTTON], "Place a block, or read a scroll"},
            {keyName(INTERACT_KEY), "Use chests, tables and stations"},
            {"Shift + " .. keyName(INTERACT_KEY), "Pick up a station or battery"},
            {keyName(CHARACTER_KEY), "Bag"},
            {keyName(STATS_KEY), "Character: gear and stats"},
            {keyName(CRAFTING_KEY), "Crafting"},
            {"Shift + click", "Send a stack to a chest, station, gear or hotbar"},
            {"Ctrl + click", "Lock an inventory slot"},
            {keyName(MINIMAP_KEY), "Map"},
        }},
        {title = "Game", column = 1, rows = {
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
        X = math.floor(w / 2 - WINDOW_W / 2),
        Y = math.floor(h / 2 - WINDOW_H / 2),
        W = WINDOW_W,
        H = WINDOW_H,
    })
        local pageW, pageH = Sheet.inner(WINDOW_W, WINDOW_H)
        page:begin(pageW, pageH, uihandler ~= nil and uihandler.showQuitConfirm)
        -- Two columns, each section in the one it says
        local columnW = math.floor((pageW - 32) / 2)
        local bottoms = {0, 0}
        for i, section in ipairs(Controls.sections()) do
            local column = section.column
            local x = (column - 1) * (columnW + 32)
            local y = page:heading(section.title, x, bottoms[column], columnW)
            for _, row in ipairs(section.rows) do
                page:text(row[1], x, y, KEY_COLOR)
                y = page:wrapped(row[2], x + KEYS_W, y, columnW - KEYS_W)
            end
            bottoms[column] = y + 10
        end
        local x = columnW + 32
        local y = page:heading("Settings", x, bottoms[2], columnW)
        SettingsRows.draw(page, x, y, columnW)
        page:text("Spells with the Dig rune break blocks, that is how you mine", 0, pageH - 25, HINT_COLOR)
        if page:button("Close", pageW - 160, pageH - 32, 160, 32) then
            onClose()
        end
        page:finish()
    Slab.EndWindow()
end

return Controls
