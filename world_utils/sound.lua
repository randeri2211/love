local Settings = require "world_utils.settings"
local Players = require "entities.players"

-- Sound effects: assets/sounds/<name>.wav(or .ogg, .mp3), a mod's sounds/<name> over the game's, the last mod to load first
-- (like pictures, see findArt). A name with no file is silent, so a sound can be asked for before it exists
-- What happens in the world is told by the computer that runs it, the host, with Sound.at, which also reaches the joined
-- players(see network/spellSync). What every computer already shows by itself(a spell's impact, its circle, a bolt) uses
-- Sound.near, only heard here, or it would be heard twice
local Sound = {}

Sound.volume = 0.7              -- What the player set, 0 to 1(see Sound.setVolume)
Sound.muteUnfocused = true      -- Silent while another window is in front(see Sound.setMuteUnfocused)
Sound.onPlay = nil              -- Called with every Sound.at and Sound.to(the host tells the other computers)
Sound.enabled = not (SERVER or RUN_TESTS or BENCHMARK or BALANCE_REPORT)

-- How loud each is next to the others, 1 for any not here. A replaced file keeps its place in the mix
local LEVELS = {
    click = 0.35, pickup = 0.4, place = 0.6, open = 0.5, craft = 0.7, jump = 0.25,
    hit = 0.45, hitFire = 0.55, hitFrost = 0.55, hitPoison = 0.5, hitLightning = 0.5, zap = 0.5, steam = 0.6,
    castBullet = 0.4, castLaser = 0.5, castArea = 0.6, enemyHurt = 0.45, slimeHurt = 0.45, boneHurt = 0.45,
    golemTell = 0.9, golemFire = 0.8, golemBreath = 0.8, stormTell = 0.6, stormFire = 0.6, stormGather = 0.7, phoenixTell = 0.5,
    phoenixFire = 0.5, phoenixScreech = 0.6, phoenixSwoop = 0.7, phoenixIce = 0.6, phoenixGale = 0.8, toadTell = 0.8, toadFire = 0.7, toadLeap = 0.6, toadLand = 0.9, toadTongue = 0.7, toadBite = 0.8, toadPop = 0.5,
    toadGulp = 0.8, toadSink = 0.7, toadBurst = 1, lordTell = 0.7, lordStep = 0.5, lordSwing = 0.7, lordHit = 1,
    lordFire = 0.9, unicornSnort = 0.7, unicornWhinny = 0.7, unicornScrape = 0.75, unicornHoof = 0.25, unicornGallop = 0.6, unicornFire = 0.6,
    unicornStomp = 1, slimeHop = 0.25, bow = 0.5, rain = 0.35, laser = 0.3, breakDirt = 0.7, breakWood = 0.7,
}
local FULL, SILENT = 6, 30      -- Tiles from the player it is heard at full loudness, and where it is gone
local VOICES = 4                -- Copies of one sound that can play at once
local GAP = 0.05                -- Least seconds between two starts of the same sound, many at once are only noise
local PITCH = 0.06              -- How much its pitch wanders, so the same sound twice in a row isnt the same
local LOOP_KEEP = 0.15          -- Seconds a loop goes on without being asked for again
local LOOP_FADE = 5             -- How fast a loop follows its loudness, a second

local bank = {}                 -- name -> {voices, next, last}, false when it has no file
local paths = {}                -- name -> its file, false when it has none
local loops = {}                -- name -> {source, level, wanted, age}


function Sound.path(name)
    if paths[name] ~= nil then
        return paths[name] or nil
    end
    paths[name] = false
    local folders = {}
    for i = #MODS, 1, -1 do
        table.insert(folders, MODS[i].path .. "sounds/")
    end
    table.insert(folders, SOUND_FOLDER)
    for i, folder in ipairs(folders) do
        for j, ending in ipairs({".wav", ".ogg", ".mp3"}) do
            if love.filesystem.getInfo(folder .. name .. ending, "file") ~= nil then
                paths[name] = folder .. name .. ending
                return paths[name]
            end
        end
    end
    return nil
end


local function load(name)
    -- A broken file or a computer with no sound device is silence, not a crash
    local path = Sound.path(name)
    if path == nil then
        return nil
    end
    local ok, source = pcall(love.audio.newSource, path, "static")
    if not ok then
        print("Couldnt load the sound " .. path .. ": " .. tostring(source))
        return nil
    end
    return source
end


function Sound.muted()
    -- Whether the game is in the background and set to be quiet there
    return Sound.muteUnfocused and not love.window.hasFocus()
end


local function play(name, level, pan, pitch)
    if not Sound.enabled or Sound.volume <= 0 or level <= 0.01 or Sound.muted() then
        return
    end
    local entry = bank[name]
    if entry == nil then
        local source = load(name)
        entry = source ~= nil and {voices = {source}, next = 1, last = -1} or false
        bank[name] = entry
    end
    local now = love.timer.getTime()
    if entry == false or now - entry.last < GAP then
        return
    end
    entry.last = now
    -- The next voice, one more until there are VOICES, then the oldest starts over
    local source = entry.voices[entry.next]
    if source == nil then
        source = entry.voices[1]:clone()
        entry.voices[entry.next] = source
    end
    entry.next = entry.next % VOICES + 1
    source:stop()
    source:setVolume(math.min(1, level * (LEVELS[name] or 1) * Sound.volume))
    source:setPitch((pitch or 1) * (1 + (love.math.random() * 2 - 1) * PITCH))
    if source:getChannelCount() == 1 then       -- Only one channel sounds can come from a side
        source:setRelative(true)
        source:setPosition(pan, 0, -1)
        source:setAttenuationDistances(1000, 1000)       -- The loudness is Sound.heard's, not the audio library's
    end
    source:play()
end


function Sound.heard(x, y, reach)
    -- How loud something at a love point is for this computer's player, 0 to 1, and from which side, -1 to 1
    -- reach makes it carry farther(thunder)
    local listener = Players.localPlayer
    if listener == nil or listener.body == nil then
        return 0, 0
    end
    local px, py = listener.body:getWorldCenter()
    local tiles = distance(x, y, px, py) / TILE_SIZE / (reach or 1)
    local level = math.max(0, math.min(1, (SILENT - tiles) / (SILENT - FULL)))
    return level * level, math.max(-1, math.min(1, (x - px) / (SILENT * TILE_SIZE) * 1.5))
end


function Sound.near(name, x, y, options)
    -- Heard on this computer only. options: volume, pitch, reach(times as far)
    options = options or {}
    local level, pan = Sound.heard(x, y, options.reach)
    play(name, level * (options.volume or 1), pan, options.pitch)
end


function Sound.at(name, x, y, options)
    -- Something in the world makes a sound, for every player near it
    Sound.near(name, x, y, options)
    if Sound.onPlay ~= nil then
        Sound.onPlay(name, x, y, options)
    end
end


function Sound.ui(name)
    -- A sound of the screens and menus
    play(name, 1, 0)
end


function Sound.to(who, name)
    -- A sound only one player hears(a level, a pickup), on whichever computer that player is
    if who == Players.localPlayer then
        play(name, 1, 0)
    elseif Sound.onPlay ~= nil and Players.isPlayer(who) then
        Sound.onPlay(name, nil, nil, nil, who)
    end
end


function Sound.loop(name, level)
    -- Keeps a sound going at a loudness while it is asked for every frame, the loudest asker wins, it fades out after
    local loop = loops[name]
    if loop == nil then
        loop = {wanted = 0, level = 0, age = 0}
        loops[name] = loop
    end
    loop.wanted = loop.age > 0 and level or math.max(loop.wanted, level)
    loop.age = 0
end


function Sound.update(dt)
    -- The loops, every frame in the menus too
    -- Muting turns everything down instead of stopping it, so what still plays is heard again on the way back
    if Sound.enabled then
        love.audio.setVolume(Sound.muted() and 0 or 1)
    end
    for name, loop in pairs(loops) do
        loop.age = loop.age + dt
        if loop.age > LOOP_KEEP then
            loop.wanted = 0
        end
        loop.level = loop.level + (loop.wanted - loop.level) * math.min(1, dt * LOOP_FADE)
        if Sound.enabled and loop.level > 0.01 and Sound.volume > 0 then
            if loop.source == nil then
                loop.source = load(name) or false
                if loop.source then
                    loop.source:setLooping(true)
                end
            end
            if loop.source then
                loop.source:setVolume(math.min(1, loop.level * (LEVELS[name] or 1) * Sound.volume))
                if not loop.source:isPlaying() then
                    loop.source:play()
                end
            end
        elseif loop.source then
            loop.source:stop()
        end
    end
end


function Sound.loopLevel(name)
    return loops[name] ~= nil and loops[name].level or 0
end


local function saveSettings()
    -- Remembered for every world, next to the saves
    Settings.save({volume = Sound.volume, muteUnfocused = Sound.muteUnfocused})
end


function Sound.setMuteUnfocused(on)
    Sound.muteUnfocused = on
    saveSettings()
end


function Sound.setVolume(volume)
    Sound.volume = math.max(0, math.min(1, math.floor(volume * 10 + 0.5) / 10))
    saveSettings()
    Sound.ui("click")
end


function Sound.loadSettings()
    local saved = Settings.load()
    if type(saved.volume) == "number" then
        Sound.volume = math.max(0, math.min(1, saved.volume))
    end
    if type(saved.muteUnfocused) == "boolean" then
        Sound.muteUnfocused = saved.muteUnfocused
    end
end


return Sound
