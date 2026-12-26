local Settings = require "world_utils.settings"
local Sound = require "world_utils.sound"
local Players = require "entities.players"
local WorldClock = require "world_utils.worldClock"
local Biomes = require "world_utils.biomes"

-- The music: one piece at a time for where this computer's player is, fading into the next one
-- A piece is a file like a sound(see Sound.path): assets/sounds/music/<name>.mp3, made by tools/soundart/makeMusic.py
-- A biome names its own piece with music = "...", the others share day, night and caves
-- Every computer picks its own from what it sees, so nothing about it goes over the network
local Music = {}

Music.volume = 0.5      -- What the player set, 0 to 1(see Music.setVolume)
Music.playing = nil     -- The piece that is on, nil in the quiet between two

local FADE = 3              -- Seconds one piece takes to go and the next to come
local SKY_FADE = 8          -- The same as the day goes by on the surface
local BOSS_FADE = 1         -- A fight doesnt wait that long
local SETTLE = 4            -- Seconds in a new place before its piece starts, so walking along a border changes nothing
local PLAYS = 2             -- Times a piece goes round before it rests
local QUIET = {35, 70}      -- Seconds of quiet then, picked between these
local ENDLESS = {title = true, boss = true}     -- Pieces that never rest
-- Whoever sees the day end hears dusk go before the night: it starts from the day's tune and ends in the night's dark
local DUSK, NIGHT = "dusk", "night"
local DUSK_TAIL = 6         -- Seconds before its end the night comes in
local EVENING = 0.5         -- How bright the day still is then(see WorldClock.light)
-- Pieces with a warmer version for a player standing in light. Both play in step, and the light where the player stands says
-- how much is heard of each
local LIT = {night = "nightLit"}
local DARK, BRIGHT = 0.4, 0.55      -- How bright it is where only the dark one is heard(moonlight is), and only the warm one
local LIT_TIME = 2.5                -- Seconds the blend takes to follow, a spell going by barely changes it
local STEP = 0.04                   -- Seconds the two may drift apart
local BOSS_RANGE = 45       -- Tiles from a boss its music is heard

local pieces = {}           -- name -> {source, level, heard, lit}, source false when it has no file, lit its warm version's
local warmth = 0            -- How much of a warm version is heard, 0 to 1
local place, waiting = nil, 0       -- The piece of the place the player is in, and how long it has been another one
local quiet = 0             -- Seconds of quiet left
local openSky = false       -- Whether the place is on the surface
local fade = FADE


local function bossNear(x, y)
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.boss and enemy.dying == nil and enemy.body ~= nil and not enemy.body:isDestroyed() then
            local bx, by = enemy.body:getWorldCenter()
            if distance(x, y, bx, by) <= BOSS_RANGE * TILE_SIZE then
                return true
            end
        end
    end
    return false
end


function Music.pick()
    -- The piece that fits right now, and whether it is one of the surface
    local player = Players.localPlayer
    if game_state ~= IN_WORLD_STATE or map == nil or player == nil or player.body == nil then
        return "title"
    end
    local x, y = player.body:getWorldCenter()
    if bossNear(x, y) then
        return "boss"
    end
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    local depth = ty - require("world_utils.generator").surfaceRow(tx, map.seed, map.settings)
    local layer = Biomes.underground(depth)
    if layer ~= nil then
        return layer.music or "caves"
    elseif WorldClock.isNight() or (WorldClock.phase() > 0.5 and WorldClock.light() < EVENING) then
        return NIGHT, true
    end
    return Biomes.surface(tx, map.seed, map.settings).music or "day", true
end


local function load(name)
    local path = Sound.path("music/" .. name)
    if path == nil then
        return false
    end
    local ok, source = pcall(love.audio.newSource, path, "stream")
    if not ok then
        print("Couldnt load the music " .. path .. ": " .. tostring(source))
        return false
    end
    source:setLooping(true)
    return source
end


local function pieceOf(name)
    if pieces[name] == nil then
        local source = load(name)
        pieces[name] = {source = source, level = 0, heard = 0, lit = source and LIT[name] and load(LIT[name]) or nil}
    end
    return pieces[name]
end


function Music.warmthAt(r, g, b)
    -- How warm the music is in a light, 0 to 1. As bright as it looks: blue moonlight looks darker than a torch
    local t = math.max(0, math.min(1, (0.3 * r + 0.6 * g + 0.1 * b - DARK) / (BRIGHT - DARK)))
    return t * t * (3 - 2 * t)
end


local function followLight(dt)
    local player = Players.localPlayer
    if game_state == IN_WORLD_STATE and player ~= nil and player.body ~= nil then
        local wanted = Music.warmthAt(require("world_utils.lighting").at(player.body:getWorldCenter()))
        warmth = warmth + (wanted - warmth) * math.min(1, dt / LIT_TIME)
    end
end


local function sound(piece, volume)
    -- Plays a piece this loud, with its warm version beside it at the same place in the tune
    local source, lit = piece.source, piece.lit
    if volume <= 0 then
        if source:isPlaying() then
            source:pause()        -- Goes on from there the next time
            if lit then lit:pause() end
        end
        return
    end
    -- Sine and cosine, so the two together stay as loud as one
    source:setVolume(volume * (lit and math.cos(warmth * math.pi / 2) or 1))
    if lit then
        lit:setVolume(volume * math.sin(warmth * math.pi / 2))
    end
    if not source:isPlaying() then
        if lit then
            lit:seek(source:tell())
            love.audio.play(source, lit)        -- Both on the same moment
        else
            source:play()
        end
    elseif lit and math.abs(lit:tell() - source:tell()) > STEP and source:tell() > 1 and lit:tell() > 1 then     -- Not while one of them just went round
        lit:seek(source:tell())
    end
end


function Music.follow(wanted, dt, surface)
    -- Which piece is on: the wanted one once the player has settled there, at once for a fight, the menu or the first one
    if place == DUSK and wanted == NIGHT then
        waiting = 0         -- It goes on to the night by itself(see Music.update)
    elseif wanted ~= place then
        waiting = waiting + dt
        if place == nil or ENDLESS[wanted] or ENDLESS[place] or waiting >= SETTLE then
            local sky = openSky and surface == true
            fade = (wanted == "boss" or place == "boss") and BOSS_FADE or sky and SKY_FADE or FADE
            place, waiting, quiet = wanted == NIGHT and sky and DUSK or wanted, 0, 0
            openSky = surface == true
        end
    else
        waiting = 0
    end
    if quiet > 0 then
        quiet = quiet - dt
        Music.playing = quiet <= 0 and place or nil
    else
        Music.playing = place
    end
end


function Music.fallNight()
    -- Dusk is over
    place, fade = NIGHT, DUSK_TAIL
    Music.playing = place
end


local function restart(name)
    local piece = pieceOf(name)
    piece.heard = 0
    if piece.source then
        piece.source:seek(0)
        if piece.lit then piece.lit:seek(0) end
    end
end


function Music.rest()
    -- A piece that went round enough makes room for a while
    quiet = QUIET[1] + love.math.random() * (QUIET[2] - QUIET[1])
    Music.playing = nil
end


function Music.update(dt)
    -- Every frame, in the menus too. Muting in the background is Sound.update's
    if not Sound.enabled then
        return
    end
    local wanted, surface = Music.pick()
    local before = Music.playing
    Music.follow(wanted, dt, surface)
    if Music.playing == DUSK and before ~= DUSK then
        restart(DUSK)
        restart(NIGHT)
    end
    local on = Music.playing ~= nil and pieceOf(Music.playing) or nil
    if on ~= nil and on.source and not ENDLESS[Music.playing] then
        on.heard = on.heard + dt
        if place == DUSK then
            if on.heard >= on.source:getDuration() - DUSK_TAIL then
                Music.fallNight()
                on = pieceOf(NIGHT)
            end
        elseif on.heard >= on.source:getDuration() * PLAYS then
            on.heard = 0
            Music.rest()
            on = nil
        end
    end
    followLight(dt)
    local step = dt / fade
    for name, piece in pairs(pieces) do
        if piece.source then
            piece.level = math.max(0, math.min(1, piece.level + (piece == on and step or -step)))
            sound(piece, piece.level * Music.volume)
        end
    end
end


function Music.setVolume(volume)
    Music.volume = math.max(0, math.min(1, math.floor(volume * 10 + 0.5) / 10))
    Settings.save({music = Music.volume})
end


function Music.loadSettings()
    local saved = Settings.load().music
    if type(saved) == "number" then
        Music.volume = math.max(0, math.min(1, saved))
    end
end

return Music
