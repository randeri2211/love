-- When the game errors it writes a crash log to the save folder(crashes/), then shows LOVE's usual error screen
-- with where the log is, so a tester can send it(the log has the version from GAME_VERSION, see constants)
-- Required first thing in main.lua, LOVE looks the handler up only when an error happens
local CrashLog = {}

CrashLog.FOLDER = "crashes"

local defaultHandler = love.errorhandler or love.errhand    -- LOVE's own error screen


local function write(msg)
    -- Writes the log and returns where it is as the player's system writes paths
    local lines = {
        GAME_NAME .. ", version " .. tostring(GAME_VERSION),
        os.date("%Y-%m-%d %H:%M:%S"),
        love.system.getOS() .. ", LOVE " .. table.concat({love.getVersion()}, ".", 1, 3),
        "",
        debug.traceback(tostring(msg), 4),
    }
    local name = os.date("crash %Y-%m-%d %H-%M-%S.txt")
    love.filesystem.createDirectory(CrashLog.FOLDER)
    assert(love.filesystem.write(CrashLog.FOLDER .. "/" .. name, table.concat(lines, "\n") .. "\n"))
    local path = love.filesystem.getSaveDirectory() .. "/" .. CrashLog.FOLDER .. "/" .. name
    if love.system.getOS() == "Windows" then
        path = path:gsub("/", "\\")
    end
    return path
end


function love.errorhandler(msg)
    -- Writing the log must never stop the error screen from showing, so it runs protected
    local ok, path = pcall(write, msg)
    local note = ""
    if ok then
        note = "\n\nA crash log was saved to:\n" .. path .. "\nPlease send it, with what you were doing when it happened."
    end
    return defaultHandler(tostring(msg) .. note)
end

return CrashLog
