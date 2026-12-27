local Net = require "network.net"
local Structures = require "world_utils.structures"
local Sleep = require "world_utils.sleep"

-- The clock and the weather on every computer(see world_utils/weather): the weather comes from the seed and the clock, so
-- the host only tells its clock now and then, and what isnt in the seed(a storm held by a boss, a forced one)
-- What it knows about boss lairs goes along(open gates, unsealed glyphs, see Structures.lairStates)
local WeatherSync = {}

local since = 0
local RATE = 2      -- Times a second


function WeatherSync.hostStep(dt)
    since = since + dt
    if since < 1 / RATE then
        return
    end
    since = 0
    Net.broadcast({type = "weather", time = map.time, hold = map.stormHold or 0, forced = map.forcedWeather,
        lairs = Structures.lairStates()})
end


Sleep.onMorning = function()
    since = 1 / RATE        -- The clock jumped, everyone hears of it this step
end


function WeatherSync.apply(message)
    local time = tonumber(message.time)
    if time == nil then
        return
    end
    -- A small difference is only the trip here, setting it back each time would make the sky stutter
    if math.abs(time - (map.time or 0)) > 0.5 then
        map.time = time
    end
    map.stormHold = math.max(0, math.min(1, tonumber(message.hold) or 0))
    Structures.applyLairStates(message.lairs)
    map.forcedWeather = type(message.forced) == "string" and message.forced or nil
end


Net.on("weather", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        WeatherSync.apply(message)
    end
end)

return WeatherSync
