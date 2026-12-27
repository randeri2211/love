require "crashLog"    -- First, so an error anywhere after this writes a crash log(see crashLog.lua)
require "registry"
require "system_utils"

require "keys"
require "assets.assetLoader"
require "world_utils.world"
require "world_utils.scene"
local Slab = require "libraries.Slab"
local debugWorldDraw = require "libraries.debugWorldDraw"
local UIHandler = require "ui.uiHandler"
local Spellbooks = require "magic.spellbooks"
local Background = require "world_utils.background"
local WorldClock = require "world_utils.worldClock"
local Weather = require "world_utils.weather"
local Lighting = require "world_utils.lighting"
local Explored = require "world_utils.explored"
local Structures = require "world_utils.structures"
local Building = require "world_utils.building"
local Spawner = require "world_utils.spawner"
local PlayerCasting = require "magic.playerCasting"
local PlayerInput = require "entities.playerInput"
local Smoothing = require "world_utils.smoothing"
local MultiplayerMenu = require "ui.multiplayerMenu"
local Theme = require "ui.theme"
local MenuBackdrop = require "ui.menuBackdrop"
local DevLink = require "devLink"
local ManaNetwork = require "world_utils.manaNetwork"
local Simulation = require "world_utils.simulation"
local Scrolls = require "items.scrolls"
local LeyLines = require "world_utils.leyLines"
local OreSight = require "world_utils.oreSight"
local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"
local Music = require "world_utils.music"
local Footsteps = require "world_utils.footsteps"
local Humanoid = require "animations.humanoid"
local Players = require "entities.players"
local DeathRules = require "world_utils.deathRules"
local Sleep = require "world_utils.sleep"
local Net = require "network.net"
require "network.worldSync"       -- Joining a hosted world(registers its messages)
local PlayerSync = require "network.playerSync"
local BlockSync = require "network.blockSync"
local EntitySync = require "network.entitySync"
local SpellSync = require "network.spellSync"
local StateSync = require "network.stateSync"
local ScreenSync = require "network.screenSync"
local LiveSync = require "network.liveSync"
local WeatherSync = require "network.weatherSync"
local Session = require "network.session"
local PortForward = require "network.portForward"
local Chat = require "ui.chat"
local Server = require "network.server"
MultiplayerMenu.start = Session.start       -- Host and Join on the multiplayer screen start the game(see network/session)
local PixelFont = require "ui.pixelFont"
local worldCanvas = nil     -- The world is drawn here first so the light can be laid over it(see love.draw)
local new_frame = false
local tickTime = 0      -- Seconds of game time not yet run as a step(see love.update)

-- The game has no one player anymore(see entities/players and docs/multiplayer-step1.md): code still reading the old
-- global player is a mistake, it stops with a message saying what to use instead of going on with nil
setmetatable(_G, {__index = function(t, key)
    if key == "player" then
        error("there is no global player: use Players.localPlayer for what this computer shows, or the player acting", 2)
    end
end})


local function moveToOtherDisplay()
    -- Test, benchmark and report runs open on the last monitor, out of the way of the one being worked on
    local count = love.window.getDisplayCount()
    if count < 2 then
        return
    end
    local w, h = love.window.getDesktopDimensions(count)
    local ww, wh = love.graphics.getDimensions()
    love.window.setPosition(math.max(0, math.floor((w - ww) / 2)), math.max(0, math.floor((h - wh) / 2)), count)
end


function love.load(args)
    love.graphics.setFont(GAME_FONT)    -- The pixel font for every text(see assets/assetLoader)
    if BALANCE_REPORT or RUN_TESTS or LOOT_GRAPH or WIKI or BENCHMARK then
        moveToOtherDisplay()
    end
    game_state = MENU_STATE
    Slab.Initialize(args)
    Theme.apply()       -- Every Slab window in the game colors
    registerAll()       -- Before the first world, placing the player on the ground asks the biomes
    if BALANCE_REPORT then
        require("tests.balanceReport").run()      -- Numbers to judge balance by(see tests/balanceReport)
        love.event.quit()
        return
    end
    if RUN_TESTS then
        local ok = require("tests.lootTests").run()   -- Loot and gear tests(see tests/lootTests)
        love.event.quit(ok and 0 or 1)
        return
    end
    if LOOT_GRAPH then
        require("tools.lootGraph.dump").run()   -- Writes the item graph data and quits(see tools/lootGraph)
        love.event.quit()
        return
    end
    if WIKI then
        require("tools.wiki.dump").run()        -- Writes the wiki's data and pictures and quits(see tools/wiki)
        love.event.quit()
        return
    end
    initVars()

    fpsTimer = love.timer.getTime()
    Sound.loadSettings()
    Music.loadSettings()
    require("ui.goals").loadSettings()
    Theme.load()

    uihandler = UIHandler:new()

    if BENCHMARK then
        require("benchmark").start()    -- Runs the performance scenarios and quits(see benchmark.lua)
    end
    if SERVER then
        local ok, problem = Server.start()     -- A dedicated server, no menu(see network/server)
        if not ok then
            print(problem)
            love.event.quit(1)
        end
        return
    end
    if BOSS_FIGHT then
        local ok, problem = require("tools.bossFight").start(BOSS_FIGHT)      -- Trying one boss(see tools/bossFight)
        if not ok then
            print(problem)
        end
        return
    end
    if TUNE_LEAP then
        local ok, problem = require("tools.leapTune").start()      -- Trying the Knight Lord's leap(see tools/leapTune)
        if not ok then
            print(problem)
        end
        return
    end
    if AUTOMATON_TEST then
        require("tools.automatonTest").start()     -- A small base with a bound automaton(see tools/automatonTest)
        return
    end
    launchMultiplayer()
end


function launchMultiplayer()
    -- --host and --join(see constants), so two windows can be tried without the menu
    local port = LAUNCH_PORT or DEFAULT_PORT
    local request = nil
    if LAUNCH_HOST ~= nil then
        request = {mode = "host", world = LAUNCH_HOST, name = LAUNCH_NAME or "Host", port = port, maxPlayers = MAX_PLAYERS}
    elseif LAUNCH_JOIN ~= nil then
        request = {mode = "join", address = LAUNCH_JOIN, name = LAUNCH_NAME or "Player", port = port}
    end
    if request ~= nil then
        local ok, problem = Session.start(request)     -- The same as the multiplayer screen(see network/session)
        if not ok then
            print(problem)
        end
    end
end


local function drawNetStatus()
    -- What the connection is doing and who is connected, top middle(see network/net.lua)
    if Net.status == nil then
        return
    end
    local w = love.graphics.getWidth()
    local text = Net.status
    if #Net.roster > 0 then
        text = text .. "  -  " .. table.concat(Net.roster, ", ")
    end
    if DEBUG and Net.role ~= "offline" then
        -- What the connection costs(see Net.traffic)
        local up, down = Net.traffic()
        text = text .. string.format("  -  up %.1f KB/s, down %.1f KB/s", up / 1024, down / 1024)
    end
    love.graphics.setColor(0, 0, 0, 0.6)
    local tw = PixelFont.width(text, 2)
    love.graphics.rectangle("fill", w / 2 - tw / 2 - 10, 6, tw + 20, PixelFont.height(2) + 10)
    love.graphics.setColor(1, 0.85, 0.4, 1)
    PixelFont.print(text, w / 2, 11, 2, "center")

    -- Who is playing, while the player list key is held in a world
    if game_state == IN_WORLD_STATE and #Net.roster > 0 and love.keyboard.isDown(PLAYER_LIST_KEY)
        and not Slab.IsAnyInputFocused() then
        local lineH = PixelFont.height(3) + 12
        -- For a host, whether the port is open to the internet and the address friends use(see network/portForward)
        local noteH = PixelFont.height(2) + 8
        local noteLines = PortForward.lines
        local boxW, boxH = 360, 70 + #Net.roster * lineH + (#noteLines > 0 and #noteLines * noteH + 10 or 0)
        for i, line in ipairs(noteLines) do
            boxW = math.max(boxW, PixelFont.width(line, 2) + 40)
        end
        local x, y = w / 2 - boxW / 2, 80
        Theme.panel(x, y, boxW, boxH)
        love.graphics.setColor(Theme.COLORS.gold)
        PixelFont.print("Players", w / 2, y + 16, 3, "center")
        for i, name in ipairs(Net.roster) do
            love.graphics.setColor(name == Net.name and Theme.COLORS.gold or Theme.COLORS.text)
            PixelFont.print(name .. (i == 1 and "  (host)" or ""), w / 2, y + 60 + (i - 1) * lineH, 3, "center")
        end
        love.graphics.setColor(Theme.COLORS.text)
        for i, line in ipairs(noteLines) do
            PixelFont.print(line, w / 2, y + 66 + #Net.roster * lineH + (i - 1) * noteH, 2, "center")
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end


function love.quit()
    if SERVER then
        Server.stop()       -- A dedicated server saves before it lets its players go(see network/server)
    end
    Net.stop()      -- Tells the others this computer left
    PortForward.finish()    -- Closes the port on the router, if hosting opened it
end

local function gameStep(dt)
    -- One fixed step of the game(see love.update)
    -- Update physics
    manageHitbox()
    p_world:update(dt)

    -- Every player acts on its command: the local one's is read from the keyboard and mouse, none while the
    -- controls are taken(a menu is open), every wind-up and held beam then stops(see entities/playerInput)
    for i, each in ipairs(Players.all) do
        local command = nil
        if each == Players.localPlayer then
            command = player_control and PlayerInput.read(each) or nil
            -- A joined computer sends its command to the host, which does the casting and building, and here moves and
            -- only shows its casts, so the wind-up starts the moment the button is pressed(see magic/playerCasting)
            each.castPreview = Net.role == "client"
            if Net.role == "client" then
                PlayerSync.sendOwn(each, command)
            end
        else
            command = each.remoteCommand     -- From across the network, later(see docs/multiplayer-step1.md)
        end
        PlayerInput.apply(each, command, dt)
    end

    -- A joined computer doesnt run the world, the host does and says what happens(see docs/multiplayer-network.md)
    if Net.role ~= "client" then
        ManaNetwork.update(dt)      -- A full player's regen fills the batteries around them(see world_utils/manaNetwork)
        Simulation.update(dt)       -- Network chunks keep running while the player is away(see world_utils/simulation)
        map.automatons:update()        -- Moved by their stones just now, the others freeze(see entities/automatons)
        map.enemies:update(dt)
        Spawner.update(dt)      -- New enemies around the player, far spawned ones go(see world_utils/spawner)
    else
        ManaNetwork.follow(dt)      -- The links and this player's network, the host moves the mana
        EntitySync.clientStep(dt)   -- The host's enemies, copied here, animate(see network/entitySync)
        StateSync.clientStep()      -- The other players wear what they wear on the host
        ScreenSync.clientStep(dt)   -- What this player's screens changed goes to the host(see network/screenSync)
    end
    map:update(dt)      -- Unloads chunks far from the player
    WorldClock.update(dt)
    Sleep.update(dt)        -- Half of the players in bed at night make it morning(see world_utils/sleep)
    if Net.role ~= "client" then
        Weather.update(dt)      -- A boss can hold a storm(see world_utils/weather)
    end
    Weather.updateLook(dt)
    spells:update(dt)
    Popups.update(dt)
    if Net.role == "host" then
        PlayerSync.hostStep(dt)     -- Where every player is, to every joined computer
        BlockSync.hostStep()        -- The blocks that changed this step
        EntitySync.hostStep(dt)     -- The enemies and drops near each joined player
        SpellSync.hostStep(dt)      -- The spells, circles and popups near each joined player
        StateSync.hostStep(dt)      -- Each joined player's own state, everyone's look
        WeatherSync.hostStep(dt)    -- The clock and the weather
        ScreenSync.hostStep()       -- The block each joined player has open
        LiveSync.hostStep(dt)       -- What blocks change on their own: a battery's mana, a forge's progress
    end
end


function love.update(dt)
    Sound.update(dt)
    Music.update(dt)
    Net.update()        -- What arrived from the other computers, before the game uses it
    PortForward.update()    -- Whether the router opened the host's port(see network/portForward)
    if SERVER then
        Server.update(dt)       -- Typed commands and its own saves
    end
    Slab.Update(dt)
    uihandler:update()
    DevLink.update(dt)      -- Commands from the Stream Deck plugin(see devLink)

    if game_state == IN_WORLD_STATE then
        -- A world with other players in it doesnt stop for one of them: a menu only takes that player's controls
        if not paused or Net.role ~= "offline" then
            for i, each in ipairs(Players.all) do
                each:updateAnimation()
            end

            -- The game runs in fixed steps of TICK seconds(the same on every computer, what the network needs),
            -- as many as the time since the last frame holds; drawing blends between the last two(see Smoothing)
            -- Far behind(a slow frame, loading) it runs MAX_TICKS_PER_FRAME and drops the rest instead of falling further behind
            Smoothing.restore()
            tickTime = tickTime + dt
            local steps = 0
            while tickTime >= TICK and steps < MAX_TICKS_PER_FRAME do
                Smoothing.remember()
                gameStep(TICK)
                tickTime = tickTime - TICK
                steps = steps + 1
            end
            if tickTime >= TICK then
                tickTime = 0
            end

            Footsteps.update(dt)

            -- Animation update, for every player, every frame so it stays smooth
            for i, each in ipairs(Players.all) do
                if (each.anim.actor:GetTransformer():GetPower("player") > 0) then
                    local vars = each.anim.actor:GetTransformer():GetVariables("player")
                    vars.time = vars.time + dt;
                end
                each.anim.actor:Update(dt);
                Humanoid.updateHeld(each.anim, love.timer.getTime())     -- What the hands hold follows the arms
            end
        end
    else
        new_frame = false
        MenuBackdrop.update(dt)
    end
    
    
    if DEBUG then
        -- Print the update fps to the console every second
        if love.timer.getTime() - fpsTimer > 1 then
            fpsTimer = love.timer.getTime()
            print("FPS: " .. love.timer.getFPS())
            print("body count: " .. p_world:getBodyCount())
        end
    end
end

function love.draw()
    if SERVER then
        return      -- A dedicated server draws nothing(see network/server)
    end
    if game_state == MENU_STATE then
        DrawMenu()
    elseif game_state == PICK_WORKD_STATE then
        DrawPickWorld()
    elseif game_state == MULTIPLAYER_STATE then
        MultiplayerMenu.draw()
    elseif game_state == IN_WORLD_STATE then
        -- Moving bodies between their last two steps(see world_utils/smoothing), put back at the end of the frame
        Smoothing.apply(paused and 1 or tickTime / TICK)
        -- Setting the camera to the player position, on whole pixels: between two pixels the pixel art tiles
        -- pick up a line of their neighbors on the tilesheet, which flickers at every tile edge while walking
        local x, y = Players.localPlayer.body:getWorldCenter()
        game_cam:lookAt(math.floor(x + 0.5), math.floor(y + 0.5))

        -- Sky and distant hills first, they move slower than the camera
        local camX, camY = game_cam:position()
        Background.drawSky(camX, camY)

        -- The world goes on its own canvas with the tile light over it(sky, torches, spells), then onto the screen
        local w, h = love.graphics.getDimensions()
        if worldCanvas == nil or worldCanvas:getWidth() ~= w or worldCanvas:getHeight() ~= h then
            worldCanvas = love.graphics.newCanvas(w, h)
        end
        love.graphics.setCanvas({worldCanvas, stencil = true})      -- The cracks of blocks need it(see Map:drawCracks)
        love.graphics.clear(0, 0, 0, 0)
        game_cam:attach()
            -- Rock walls behind the caves, then the blocks over them
            Background.drawWalls(camX, camY)
            Structures.drawBackWalls(camX, camY)    -- The walls inside buildings(see world_utils/structures)
            -- Map draws entities aswell
            map:draw()
            for i, each in ipairs(Players.all) do
                if not each:isDead() and not Sleep.draw(each) then
                    each.anim.actor:Draw()
                end
            end
            map:drawFront()     -- Bog, over the legs of whoever is in it
            Weather.draw(camX, camY, Lighting.skyFloor)     -- Rain and snow, dark at night like the rest
            Lighting.update()
            Lighting.draw()
            Explored.update()      -- What is lit on the screen goes on the map(see world_utils/explored)
        game_cam:detach()
        love.graphics.setCanvas()
        love.graphics.push("all")
        love.graphics.setBlendMode("alpha", "premultiplied")
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(worldCanvas)
        love.graphics.pop()

        -- Spells over the light, so magic glows at night, then where the selected block would go
        game_cam:attach()
            map:drawGlow()      -- Mana in batteries and the like shines like the spells
            LeyLines.draw(camX, camY)  -- Only while the Ley Goggles are worn(see world_utils/leyLines)
            ManaNetwork.draw()
            if uihandler.showMap and uihandler.minimap ~= nil and uihandler.minimap.showAnchors then
                Simulation.drawOutlines()   -- The chunks the anchors keep running, while the minimap shows them
            end
            map.enemies:drawOverheads()
            map.automatons:drawOverheads()
            spells:draw()
            map.enemies:drawCasting()
            map.automatons:drawCasting()
            map.enemies:drawEcho()     -- Only while the Echo Charm is worn(see Enemies:drawEcho)
            OreSight.draw()     -- Only while the Prospector's Loupe is worn(see world_utils/oreSight)
            for i, each in ipairs(Players.all) do
                PlayerCasting.draw(each)
            end
            Popups.draw()       -- Words over the world, a shield's "Blocked"(see world_utils/popups)
            PlayerSync.drawNames()
            local screen = uihandler.characterScreen
            if screen ~= nil then
                screen:drawWorld()      -- An automaton's patrol points while its stone is open
            end
            if not paused and Slab.IsVoidHovered() and not (screen ~= nil and screen:marking()) then
                local mx, my = mouseToLove()
                Building.drawPreview(Players.localPlayer, mx, my)
            end
            if not new_frame then
                new_frame = true
            end
            if DEBUG then
                -- player:debugDraw()
                -- Physics shapes around the player(the world is infinite sideways)
                local px, py = Players.localPlayer.body:getWorldCenter()
                debugWorldDraw(p_world, px - SCREEN_X / 2, py - SCREEN_Y / 2, SCREEN_X, SCREEN_Y)
            end
        game_cam:detach()
        Smoothing.restore()     -- The game has its bodies back before anything else reads them

        tooltipDraw()
        uihandler:draw()    -- HP and mana bars
        Chat.draw()         -- What was said, in a shared world
        
        if DEBUG then
            debugPrint()
        end
    end
    Slab.Draw()
    if game_state == IN_WORLD_STATE then
        uihandler:drawTop()
    end
    drawNetStatus()
end

function love.wheelmoved(x, y)
    local localPlayer = Players.localPlayer     -- The wheel and keys act for this computer's player
    -- The mouse wheel moves the hotbar selection, with shift held it moves through the spells instead
    -- Nothing while a window is open(Slab uses the wheel to scroll)
    -- Over the debug item list the wheel scrolls it
    if game_state == IN_WORLD_STATE and uihandler.itemBrowser ~= nil and uihandler.itemBrowser:wheel(y) then
        return
    end
    if game_state == IN_WORLD_STATE and uihandler.grimoire ~= nil and uihandler.grimoire:wheel(y) then
        return
    end
    if game_state == IN_WORLD_STATE and not paused and uihandler.characterScreen == nil and uihandler.spellEditor == nil and y ~= 0 then
        local step = y > 0 and -1 or 1
        if love.keyboard.isDown("lshift", "rshift") then
            Spellbooks.selectStep(localPlayer.spellbook, step)
        else
            localPlayer.hotbarSlot = (localPlayer.hotbarSlot - 1 + step) % HOTBAR_SIZE + 1
        end
    elseif game_state == IN_WORLD_STATE and uihandler.characterScreen ~= nil then
        uihandler.characterScreen:wheel(y)
    elseif game_state == IN_WORLD_STATE and uihandler.spellEditor ~= nil then
        uihandler.spellEditor:wheel(y)
    elseif game_state == PICK_WORKD_STATE then
        ScrollWorlds(y)
    end
end

function love.keypressed(key)
    local localPlayer = Players.localPlayer     -- The wheel and keys act for this computer's player
    -- Escape closes the chat line first, then the top open menu, or asks to quit when nothing is open
    if key == EXIT_KEY and Chat.open then
        Chat.close()
        return
    end
    if key == EXIT_KEY then
        uihandler:escape()
        return
    end

    -- Other keys do nothing while the quit confirmation or the pause menu is open
    if uihandler.showQuitConfirm or uihandler.showPauseMenu then
        return
    end

    -- Typing in a text box(like a spell name) shouldnt trigger game keys
    if Slab.IsAnyInputFocused() then
        return
    end

    -- The spell editor gets keys first while it is open(binding a key to a spell)
    if uihandler.spellEditor ~= nil and uihandler.spellEditor:handleKey(key) then
        return
    end

    -- The controls screen opens anywhere: the main menu, the world list and a world
    if key == CONTROLS_KEY then
        uihandler:toggleControls()
        return
    end

    -- IN_WORLD State handling
    if game_state == IN_WORLD_STATE and key == CHAT_KEY and Net.role ~= "offline" then
        Chat.toggle()
        return
    end
    if game_state == IN_WORLD_STATE then
        -- Check pausing first
        if key == PAUSE_KEY then
            paused = not paused
            player_control = not paused
        -- Spell editor key works while paused so the editor can be closed
        elseif key == SPELL_EDITOR_KEY then
            uihandler:toggleSpellEditor()
        elseif key == CHARACTER_KEY then
            uihandler:toggleCharacterScreen()
        elseif key == STATS_KEY then
            uihandler:toggleCharacterScreen("character")
        elseif key == CRAFTING_KEY then
            uihandler:toggleCharacterScreen("crafting")
        elseif key == GRIMOIRE_KEY then
            uihandler:toggleGrimoire()
        elseif key == ITEM_LIST_KEY then
            uihandler:toggleItemBrowser()
        -- Save and load the open world, saving while paused is fine
        -- A joined world is saved by its host, and loading would throw the other players out(see network/worldSync)
        elseif key == SAVE_KEY then
            if currentWorld ~= nil then
                saveScene(currentWorld)
            end
        elseif key == LOAD_KEY then
            if currentWorld ~= nil and Net.role == "offline" and hasSave(currentWorld)
                and not DeathRules.of(map.settings).final then     -- No way back from a hardcore death
                loadScene(currentWorld)
            end
        elseif not paused then
            if key == INTERACT_KEY then
                localPlayer:interact(love.keyboard.isDown("lshift", "rshift"))
            elseif key == DEBUG_SLOWER_KEY then
                localPlayer:addStat("swiftness", -10)
            elseif key == DEBUG_FASTER_KEY then
                localPlayer:addStat("swiftness", 10)
            elseif key == SPAWN_ZOMBIE_KEY then
                local mx, my = mouseToLove()
                map.enemies:addEnemy(ENTITY_REGISTRY.Zombie:new(mx, my))
            -- Number keys pick a hotbar slot(0 is the tenth), with shift held they pick the spell bound to them
            elseif key:match("^%d$") then
                if love.keyboard.isDown("lshift", "rshift") then
                    Spellbooks.selectByKey(localPlayer.spellbook, key)
                else
                    localPlayer.hotbarSlot = key == "0" and 10 or tonumber(key)
                end
            elseif key == DEBUG_CASTER_KEY then
                -- A test caster at the mouse(see entities/debugCaster)
                local mx, my = mouseToLove()
                map.enemies:addEnemy(ENTITY_REGISTRY.DebugCaster:new(mx, my))
            elseif key == DEBUG_GLYPH_WALL_KEY then
                -- A glyph wall at the mouse that teaches a rune this character doesnt know yet(any rune when it knows all)
                local Knowledge = require "magic.knowledge"
                local names = {}
                for name in pairs(RUNE_REGISTRY) do
                    if not Knowledge.knows(localPlayer.knowledge, name) then
                        table.insert(names, name)
                    end
                end
                if #names == 0 then
                    for name in pairs(RUNE_REGISTRY) do
                        table.insert(names, name)
                    end
                end
                local mx, my = mouseToMap()
                local wall = map:newBlock("GlyphWall", mx, my)
                wall.rune = names[love.math.random(#names)]
                map:set(mx, my, wall)
            elseif key == DEBUG_WEATHER_KEY then
                -- Storm, rain, clear, then the world's own weather again(only the host's counts, see network/weatherSync)
                local after = {none = "storm", storm = "rain", rain = "clear"}
                map.forcedWeather = after[map.forcedWeather or "none"]
                uihandler:toast("Weather: " .. (map.forcedWeather or "as the world has it"))
            elseif key == DEBUG_FORGET_KEY then
                -- Back to only the starting runes, so glyph walls have something to teach
                require("magic.knowledge").forget(localPlayer.knowledge)
                uihandler:toast("Forgot every rune but " .. table.concat(STARTING_RUNES, ", "))
            elseif key == DEBUG_GIVE_KEY then
                -- Every armor piece and every wand part, to test equipment
                local Inventories = require "items.inventories"
                for name, item in pairs(ITEM_REGISTRY) do
                    if item.armor ~= nil or item.part ~= nil then
                        Inventories.add(localPlayer.inventory, name, 1)
                    end
                end
            else
                uihandler:checkKeyIngame(key)
            end
        end
    end
end
