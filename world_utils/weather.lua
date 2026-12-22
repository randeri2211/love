local WorldClock = require "world_utils.worldClock"
local Biomes = require "world_utils.biomes"
local ElementFx = require "magic.elementFx"
local Sound = require "world_utils.sound"
local Players = require "entities.players"

-- Rain, snowfall and thunderstorms over the open world
-- The weather of a day comes from the world seed and the day(Weather.scheduled), so nothing about it is saved: two of
-- every five days have a thunderstorm, some of the others have rain, a world's first day is always clear
-- What falls is up to the biome(its precipitation: "rain" by default, "snow", or false for none, a desert's storms are
-- dry). The Storm Elemental holds a storm over the world while it is fought(a boss with holdsStorm)
-- A wet biome has rain of its own on top(its drizzle, see Weather.at)
-- The host decides(map.stormHold, map.forcedWeather) and tells the joined computers with its clock(see
-- network/weatherSync), everyone draws their own rain
local Weather = {}

local STORM_DAYS = {{1, 3}, {2, 4}, {1, 4}}     -- Which two days of five have a storm(the first is day 0)
local sinceFlash, nextFlash = 0, 6              -- Lightning far away, only for looks


local function hash(i, salt)
    -- Repeatable number from 0 to 1
    local v = math.sin(i * 12.9898 + ((map.seed or 0) % 10007) * 0.731 + salt * 78.233) * 43758.5453
    return v - math.floor(v)
end


function Weather.dayKind(day)
    -- "storm", "rain" or nil for a clear day
    if day < 1 then
        return nil
    end
    local days = STORM_DAYS[math.floor(hash(math.floor(day / 5), 1) * #STORM_DAYS) + 1]
    if day % 5 == days[1] or day % 5 == days[2] then
        return "storm"
    end
    return hash(day, 2) < RAIN_CHANCE and "rain" or nil
end


function Weather.scheduled(time)
    -- The weather the seed gives at a game time: its kind(nil when clear) and strength, which comes and goes slowly
    local length = WorldClock.dayLength()
    local day = math.floor((time or 0) / length)
    local kind = Weather.dayKind(day)
    if kind == nil then
        return nil, 0
    end
    local span = WEATHER_SPAN[1] + hash(day, 3) * (WEATHER_SPAN[2] - WEATHER_SPAN[1])
    local start = (0.05 + hash(day, 4) * (0.9 - span)) * length
    local into = time - day * length - start
    local left = span * length - into
    if into <= 0 or left <= 0 then
        return nil, 0
    end
    return kind, math.min(1, into / WEATHER_FADE, left / WEATHER_FADE)
end


function Weather.now()
    -- What the weather is: "storm", "rain" or nil, and its strength from 0 to 1
    if map == nil then
        return nil, 0
    end
    local kind, strength
    if map.forcedWeather ~= nil then
        kind, strength = map.forcedWeather, 1       -- For testing, "clear" is no weather
        if kind == "clear" then
            kind, strength = nil, 0
        end
    else
        kind, strength = Weather.scheduled(map.time)
    end
    local held = map.stormHold or 0
    if held > 0 and (kind ~= "storm" or held > strength) then
        return "storm", held
    end
    return kind, strength
end


local function drizzle(chance)
    -- Strength of a wet biome's own rain now, from the seed and the clock like the rest
    local length = WorldClock.dayLength() * DRIZZLE_SPAN
    local index = math.floor((map.time or 0) / length)
    if hash(index, 7) >= chance then
        return 0
    end
    local into = (map.time or 0) - index * length
    return math.max(0, math.min(1, into / WEATHER_FADE, (length - into) / WEATHER_FADE))
end


function Weather.at(tx)
    -- The weather over a column: the world's, and in a biome with a drizzle(a marsh) its own rain on top, fading in
    -- from the biome's border. Returns the kind, strength and the biome
    local kind, strength = Weather.now()
    local biome, _, share = Biomes.surface(tx, map.seed, map.settings)
    if biome.drizzle ~= nil and kind ~= "storm" and map.forcedWeather == nil then
        local own = drizzle(biome.drizzle) * (share * 2 - 1)
        if own > strength then
            return "rain", own, biome
        end
    end
    return kind, strength, biome
end


local function onScreen()
    -- The weather over the middle of the screen, what the sky and the daylight look like
    if map == nil or game_cam == nil then
        return Weather.now()
    end
    local x = game_cam:position()
    return Weather.at(math.floor(x / TILE_SIZE))
end


function Weather.isStorm()
    -- True while a thunderstorm is strong enough to call lightning down
    local kind, strength = Weather.now()
    return kind == "storm" and strength >= 0.5
end


function Weather.openSky(tx, ty)
    -- True when nothing solid is over a tile(love tiles, y down), so rain and lightning reach it
    local mx, my = tx + map.center.x + 1, map.center.y + 1 - ty
    if ty >= require("world_utils.generator").surfaceRow(tx, map.seed, map.settings) + WALL_START then
        return false
    end
    for up = 1, STORM_SKY do
        if map:isSolid(mx, my + up) then
            return false
        end
    end
    return true
end


function Weather.groundUnder(tx, ty)
    -- The row of the first solid tile lightning coming down a column meets, looking from STORM_SKY tiles over ty
    for row = ty - STORM_SKY, ty + STORM_SKY do
        if map:isSolid(tx + map.center.x + 1, map.center.y + 1 - row) then
            return row
        end
    end
    return ty + STORM_SKY
end


function Weather.strike(x, y)
    -- A bolt from the clouds down to a love point, on every computer near it(see ElementFx.bolt). Only the look
    ElementFx.bolt(x + (love.math.random() - 0.5) * 6 * TILE_SIZE, y - STORM_SKY * TILE_SIZE, x, y, true)
end


function Weather.update(dt)
    -- Host: a boss that holds the storm keeps it going, it lets go slowly when the fight is over
    local held = false
    for i, enemy in ipairs(map.enemies.enemies) do
        held = held or (enemy.holdsStorm == true and not enemy.dying)
    end
    local hold = map.stormHold or 0
    map.stormHold = held and math.min(1, hold + dt / 2) or math.max(0, hold - dt / WEATHER_FADE)
end


-- Drawing
function Weather.flash()
    -- How much a lightning strike lights everything up now, 0 to 1
    return map.forcedWeather ~= "clear" and ElementFx.skyFlash or 0
end


function Weather.shade(color)
    -- A sky, hill or daylight color under the clouds, lit up by lightning
    local kind, strength = onScreen()
    local dark = kind ~= nil and 1 - strength * (kind == "storm" and STORM_SHADE or RAIN_SHADE) or 1
    local flash = Weather.flash() * STORM_FLASH
    if dark == 1 and flash == 0 then
        return color
    end
    local gray = (color[1] + color[2] + color[3]) / 3
    local mix = kind ~= nil and strength * 0.5 or 0      -- Clouds take the color out too
    local result = {}
    for i = 1, 3 do
        local c = (color[i] + (gray - color[i]) * mix) * dark
        result[i] = c + (1 - c) * flash
    end
    return result
end


function Weather.starShade()
    -- How much of the stars shows through the clouds
    local kind, strength = onScreen()
    return kind ~= nil and 1 - strength or 1
end


function Weather.rainSound()
    -- As loud as the rain over the player is strong, quieter deeper underground. Snow falls without a sound
    local listener = Players.localPlayer
    if listener == nil or listener.body == nil then
        return
    end
    local x, y = listener.body:getWorldCenter()
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    local kind, strength, biome = Weather.at(tx)
    if kind == nil or biome == nil or (biome.precipitation or "rain") ~= "rain" then
        return
    end
    local under = ty - require("world_utils.generator").surfaceRow(tx, map.seed, map.settings)
    Sound.loop("rain", strength * math.max(0, 1 - math.max(0, under) / RAIN_SOUND_DEPTH))
end


function Weather.updateLook(dt)
    -- Every computer: the sound of rain, and lightning far away lights the sky now and then in a storm
    Weather.rainSound()
    if ElementFx.skyFlash ~= nil then
        ElementFx.skyFlash = ElementFx.skyFlash > 0.01 and ElementFx.skyFlash * math.exp(-dt * 5) or nil
    end
    if not Weather.isStorm() then
        return
    end
    sinceFlash = sinceFlash + dt
    if sinceFlash >= nextFlash then
        sinceFlash, nextFlash = 0, 5 + love.math.random() * 9
        ElementFx.skyFlash = math.max(ElementFx.skyFlash or 0, 0.35 + love.math.random() * 0.25)
    end
end


local function column(tx, i)
    -- Repeatable number for drop i of a tile column
    local v = math.sin(tx * 91.7 + i * 47.3) * 43758.5453
    return v - math.floor(v)
end


function Weather.draw(camX, camY, floorOf)
    -- World space, under the light(so rain at night is dark): what falls in every column on the screen, down to the
    -- first solid block in it. floorOf(tx) is that row(see Lighting.skyFloor), nil when the column has no open sky
    local w, h = love.graphics.getDimensions()
    local top, bottom = camY - h / 2 - TILE_SIZE, camY + h / 2
    local time = love.timer.getTime()
    local tx1, tx2 = math.floor((camX - w / 2) / TILE_SIZE) - 1, math.floor((camX + w / 2) / TILE_SIZE) + 1
    love.graphics.push("all")
    love.graphics.setLineWidth(1.5)
    for tx = tx1, tx2 do
        local kind, strength, biome = Weather.at(tx)
        local row = kind ~= nil and floorOf(tx)
        local floor = row and math.min(bottom, row * TILE_SIZE)
        if floor and floor > top then
            local drops = math.ceil(strength * (kind == "storm" and 4 or 2))
            local falls = biome.precipitation
            if falls == "snow" then
                for i = 1, drops * 2 do      -- Slow and small, so more of them
                    local speed = SNOW_FALL * (0.7 + 0.6 * column(tx, i + 20))
                    -- Where it is in the world, so walking doesnt carry the snow along
                    local y = top + (column(tx, i) * 4000 + time * speed - top) % (h + TILE_SIZE)
                    if y < floor then
                        local sway = math.sin(time * 1.3 + tx + i * 2) * 10
                        love.graphics.setColor(0.95, 0.97, 1, 0.8)
                        love.graphics.rectangle("fill", math.floor((tx + column(tx, i + 10)) * TILE_SIZE + sway), math.floor(y), 3, 3)
                    end
                end
            elseif falls ~= false then
                for i = 1, drops do
                    local speed = RAIN_FALL * (0.85 + 0.3 * column(tx, i + 20))
                    local y = top + (column(tx, i) * 4000 + time * speed - top) % (h + TILE_SIZE)
                    local x = (tx + column(tx, i + 10)) * TILE_SIZE
                    if y < floor then
                        love.graphics.setColor(0.75, 0.85, 1, 0.65)
                        love.graphics.line(x, y, x - 3, math.min(floor, y + 18))
                    elseif y < floor + 40 and row * TILE_SIZE <= bottom then
                        love.graphics.setColor(0.75, 0.85, 1, 0.5)      -- A splash where it landed
                        love.graphics.rectangle("fill", x - 4, floor - 3, 2, 2)
                        love.graphics.rectangle("fill", x + 3, floor - 4, 2, 2)
                    end
                end
            end
        end
    end
    love.graphics.pop()
end

return Weather
