require "constants"

function love.conf(t)
    t.window.width = SCREEN_X
    t.window.height = SCREEN_Y
    t.window.vsync = -1 -- -1 on
    t.window.title = GAME_NAME
    t.console = not RELEASE     -- The console window is for development
    -- A build saves in its own folder(%APPDATA%/Magiam fac), development keeps the folder it always had
    if RELEASE then
        t.identity = GAME_NAME
    end
end