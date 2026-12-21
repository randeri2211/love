require "constants"

function love.conf(t)
    t.window.width = SCREEN_X
    t.window.height = SCREEN_Y
    t.window.vsync = -1 -- -1 on
    t.window.title = GAME_NAME
    t.window.icon = "assets/icon.png"   -- The orb and glyphs(made by tools/build/makeIcon.py, the exe gets the same)
    t.console = not RELEASE     -- The console window is for development
    -- A build saves in its own folder(%APPDATA%/Magiam fac), development keeps the folder it always had
    if RELEASE then
        t.identity = GAME_NAME
    end
    if SERVER then
        -- A dedicated server shows no window: the game's images need one to load, so it has a 1 pixel one off the
        -- screen that draws nothing, and the console shows what happens(see network/server)
        t.window.width, t.window.height = 1, 1
        t.window.borderless = true
        t.window.vsync = 0
        t.window.x, t.window.y = -10000, -10000
        t.window.title = GAME_NAME .. " server"
        t.console = true
    end
end