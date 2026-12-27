local DeathRules = require "world_utils.deathRules"
local Sleep = require "world_utils.sleep"
require "ui.menu"
local Minimap = require "ui.minimap"
local Players = require "entities.players"
local MultiplayerMenu = require "ui.multiplayerMenu"
local Net = require "network.net"
local Slab = require "libraries.Slab"
local SpellEditor = require "ui.spellEditor"
local CharacterScreen = require "ui.characterScreen"
local Hud = require "ui.hud"
local Grimoire = require "ui.grimoire"
local ItemBrowser = require "ui.itemBrowser"
local Theme = require "ui.theme"
local Controls = require "ui.controls"
local PixelFont = require "ui.pixelFont"
local Spellbooks = require "magic.spellbooks"
local Chat = require "ui.chat"
local Sound = require "world_utils.sound"
local Sheet = require "ui.sheet"
local SettingsRows = require "ui.settingsRows"
local Goals = require "ui.goals"

local UIHandler = {}

function UIHandler:new()
    uihandler = {}
    setmetatable(uihandler,self)
    self.__index = self

    uihandler.showMap = false
    uihandler.spellEditor = nil     -- Open spell editor, nil when closed
    uihandler.characterScreen = nil -- Open character and inventory screen, nil when closed(the game keeps running)
    uihandler.grimoire = nil        -- Open grimoire, nil when closed(the game keeps running)
    uihandler.itemBrowser = nil     -- Debug list of every item, nil when closed
    uihandler.toasts = {}           -- Short messages at the top of the screen, {text, color, time}
    uihandler.showQuitConfirm = false
    uihandler.leavingWorld = false  -- The confirmation is for going back to the main menu instead of quitting
    uihandler.wasPaused = false     -- Pause state to go back to when the quit confirmation is cancelled
    uihandler.showPauseMenu = false
    uihandler.showControls = false  -- The controls screen, over the main menu or the world
    uihandler.pauseMessage = nil    -- Feedback line in the pause menu, like "Saved"

    return uihandler
end


function UIHandler:escape()
    -- Closes the top open menu, if nothing is open opens the pause menu in a world or asks to quit
    if self.showQuitConfirm then
        self:closeQuitConfirm()
    elseif self.showControls then
        self:toggleControls()
    elseif self.showPauseMenu then
        self:closePauseMenu()
    elseif self.itemBrowser ~= nil then
        self:toggleItemBrowser()
    elseif self.grimoire ~= nil then
        self:toggleGrimoire()
    elseif self.characterScreen ~= nil and self.characterScreen:typing() then
        self.characterScreen:blockPanel():stopTyping()
    elseif self.characterScreen ~= nil and self.characterScreen:marking() then
        self.characterScreen:blockPanel():stopMarking()
    elseif self.characterScreen ~= nil then
        self:toggleCharacterScreen()
    elseif self.spellEditor ~= nil then
        -- Escape cancels binding a key first, then closes the editor
        if self.spellEditor.bindingKey or self.spellEditor.bindingQuick then
            self.spellEditor.bindingKey, self.spellEditor.bindingQuick = false, false
        else
            self:toggleSpellEditor()
        end
    elseif self.showMap then
        self.showMap = false
    elseif game_state == PICK_WORKD_STATE then
        -- Escape closes an open world dialog first, then goes back to the main menu
        if not closeWorldDialogs() then
            game_state = MENU_STATE
        end
    elseif game_state == MULTIPLAYER_STATE then
        MultiplayerMenu.close()
    elseif game_state == IN_WORLD_STATE then
        self:openPauseMenu()
    else
        self:openQuitConfirm()
    end
end


function UIHandler:openPauseMenu()
    self.showPauseMenu = true
    self.pauseMessage = nil
    paused = true
    player_control = false
end


function UIHandler:closePauseMenu()
    self.showPauseMenu = false
    paused = false
    player_control = true
end


function UIHandler:pauseMenu()
    -- Escape menu in a world: resume, save, load the last save or quit on the left, the settings on the right
    local w, h = love.graphics.getDimensions()
    local ww, wh = 620, 276

    Slab.BeginWindow("PauseMenu", {
        Title = "Paused",
        AllowMove = false,
        AllowResize = false,
        AutoSizeWindow = false,
        ShowMinimize = false,
        NoSavedSettings = true,
        X = math.floor(w / 2 - ww / 2),
        Y = math.floor(h / 2 - wh / 2),
        W = ww,
        H = wh,
    })
        self.pauseSheet = self.pauseSheet or Sheet:new("PauseSheet")
        local sheet = self.pauseSheet
        local pageW, pageH = Sheet.inner(ww, wh)
        sheet:begin(pageW, pageH, self.showControls or self.showQuitConfirm)
        local buttonW = 260
        local y = sheet:heading(sheet:fit(currentWorld or "Joined world", buttonW), 0, 0, buttonW) + 4
        local function button(label, disabled)
            local clicked = sheet:button(label, 0, y, buttonW, 34, {disabled = disabled})
            y = y + 42
            return clicked
        end
        if button("Resume") then
            self:closePauseMenu()
        end
        -- A joined world is saved by its host, and loading the last save would throw the other players out
        if button("Save", currentWorld == nil) then
            saveScene(currentWorld)
            self.pauseMessage = "Saved"
        end
        -- Load goes back to the last save, a world that was never saved has nothing to load
        if button("Load last save", currentWorld == nil or Net.role ~= "offline" or not hasSave(currentWorld)
            or DeathRules.of(map.settings).final) then       -- No way back from a hardcore death
            loadScene(currentWorld)
            self:closePauseMenu()
        end
        if button("Main menu") then
            self:openQuitConfirm(true)
        end
        if button("Quit game") then
            self:openQuitConfirm()
        end

        local x = buttonW + 28
        local top = SettingsRows.draw(sheet, x, sheet:heading("Settings", x, 0, pageW - x) + 4, pageW - x)
        if sheet:button("Controls", x, top + 12, pageW - x, 34) then
            self:toggleControls()
        end
        if self.pauseMessage ~= nil then
            sheet:text(self.pauseMessage, x, pageH - Sheet.LINE, Theme.COLORS.good)
        end
        sheet:finish()
    Slab.EndWindow()
end


function UIHandler:openQuitConfirm(leavingWorld)
    -- Pauses the game behind the confirmation, leavingWorld asks about going back to the main menu instead
    self.showQuitConfirm = true
    self.leavingWorld = leavingWorld == true
    self.wasPaused = paused
    paused = true
    player_control = false
end


function UIHandler:closeQuitConfirm()
    self.showQuitConfirm = false
    self.leavingWorld = false
    paused = self.wasPaused
    player_control = not paused
end


function UIHandler:leaveWorld(save, reason)
    -- Back to the main menu from a world, saving it first when asked
    -- A multiplayer game goes back to the multiplayer screen instead, saying why when there is a reason(the host
    -- stopped)
    -- Every world menu closes(the character screen puts a held stack back first, so the save keeps it)
    self.showQuitConfirm, self.leavingWorld, self.showPauseMenu, self.showControls = false, false, false, false
    if self.characterScreen ~= nil then
        self:toggleCharacterScreen()
    end
    self.spellEditor, self.grimoire, self.itemBrowser, self.showMap = nil, nil, nil, false
    self.toasts = {}
    Slab.SetInputFocus(nil)
    if save and currentWorld ~= nil then       -- A joined world isnt this computer's to save(see network/worldSync)
        saveScene(currentWorld)
    end
    -- A fresh empty world until the next one is picked, like when the game starts
    initVars()
    game_state = MENU_STATE
    local online = Net.role ~= "offline" or reason ~= nil
    if Net.role ~= "offline" then
        Net.stop()      -- Hosting ends with the world, a joined player leaves the host
    end
    if online then
        MultiplayerMenu.open(reason)
    end
end


function UIHandler:toggleSpellEditor()
    -- Opens the editor on the player spellbook and pauses the game while editing
    if self.showQuitConfirm or self.showPauseMenu then
        return
    end
    if self.spellEditor == nil then
        self.spellEditor = SpellEditor:new(Players.localPlayer.spellbook)
        paused = true
    else
        self.spellEditor = nil
        paused = false
        -- The spell name box goes away with the editor, so it cant keep the keyboard focus
        Slab.SetInputFocus(nil)
    end
    player_control = not paused
end


function UIHandler:toggleCharacterScreen(middle)
    -- The bag with middle("character", "crafting" or nil for nothing) open next to it, the world keeps going behind it
    -- A key pressed again closes what it opened: the window, and the bag too when that came with it
    if self.showQuitConfirm or self.showPauseMenu or self.spellEditor ~= nil then
        return
    end
    if self.characterScreen == nil then
        self.grimoire = nil     -- One big screen at a time
        self.characterScreen = CharacterScreen:new(Players.localPlayer)
        self.characterScreen:show(middle)
        self.characterScreen.openedWith = middle
    elseif middle ~= nil and (self.characterScreen.middle ~= middle or self.characterScreen.openedWith ~= middle) then
        self.characterScreen:toggle(middle)
    else
        self.characterScreen:close()
        self.characterScreen = nil
    end
end


function UIHandler:openStation(block)
    -- Interacting with a block that has slots(an arcane table) opens it next to the inventory
    if self.showQuitConfirm or self.showPauseMenu or self.spellEditor ~= nil then
        return
    end
    Sound.ui("open")
    if self.characterScreen == nil then
        self.characterScreen = CharacterScreen:new(Players.localPlayer, block)
    else
        self.characterScreen:openBlock(block)
    end
end


function UIHandler:openCrafting()
    -- Interacting with a crafting station, what it makes is in the Crafting window
    if self.showQuitConfirm or self.showPauseMenu or self.spellEditor ~= nil then
        return
    end
    Sound.ui("open")
    if self.characterScreen == nil then
        self:toggleCharacterScreen("crafting")
    else
        self.characterScreen:show("crafting")
    end
end


function UIHandler:toggleGrimoire()
    -- The grimoire, closes the character screen so they dont overlap
    if self.showQuitConfirm or self.showPauseMenu or self.spellEditor ~= nil then
        return
    end
    if self.grimoire == nil then
        if self.characterScreen ~= nil then
            self:toggleCharacterScreen()
        end
        self.grimoire = Grimoire:new(Players.localPlayer)
    else
        self.grimoire = nil
    end
end


function UIHandler:toggleItemBrowser()
    -- Debug: every item with a filter, its text box lets go of the keyboard when it closes
    if self.itemBrowser == nil then
        self.itemBrowser = ItemBrowser:new(Players.localPlayer)
    else
        self.itemBrowser = nil
        Slab.SetInputFocus(nil)
    end
end


function UIHandler:toggleControls()
    -- The controls screen, the game keeps its pause state behind it
    self.showControls = not self.showControls
end


function UIHandler:toast(text, color)
    -- A short message at the top of the screen that fades(learning a rune)
    table.insert(self.toasts, {text = text, color = color, time = 0})
end


function UIHandler:checkKeyIngame(key)
    -- This will handle things like opening inventory on pressing the inventory
    if key == MINIMAP_KEY then
        self.showMap = not self.showMap
    end
end


function UIHandler:update()
    -- Safety net: a text box can only keep keyboard focus while a window that has one is open,
    -- a stale focus blocks every game key and crashes Slab when a key is typed into a box that isnt drawn
    if Slab.IsAnyInputFocused() and self.spellEditor == nil and self.itemBrowser == nil and not worldNameOpen()
        and game_state ~= MULTIPLAYER_STATE and not Chat.open
        and not (self.characterScreen ~= nil and self.characterScreen:typing()) then
        Slab.SetInputFocus(nil)
    end

    if game_state == MENU_STATE then
        Menu()
    elseif game_state == PICK_WORKD_STATE then
        PickWorld()
    elseif game_state == MULTIPLAYER_STATE then
        MultiplayerMenu.update()
    elseif game_state == IN_WORLD_STATE then
        Chat.update()       -- The line to type in, when open(see ui/chat)
        Goals.update(love.timer.getDelta())
        if Players.localPlayer.lost then
            Theme.inputBlocked = self.showPauseMenu or self.showQuitConfirm or self.showControls
            if Theme.clicked(self:lostButton()) then
                self:leaveWorld(false, map.remote and "Your character died for good, join again to start a new one" or nil)
                return
            end
        end
        if self.showMap then
            self:map()
        end

        if self.itemBrowser ~= nil then
            if self.itemBrowser.owner ~= Players.localPlayer then
                self.itemBrowser = nil
            else
                self.itemBrowser:update()
            end
        end

        if self.grimoire ~= nil then
            if self.grimoire.owner ~= Players.localPlayer then
                self.grimoire = nil
            else
                self.grimoire:update()
            end
        end

        if self.characterScreen ~= nil then
            -- Loading a world makes a new player, the screen closes with the old one
            if self.characterScreen.owner ~= Players.localPlayer then
                self.characterScreen = nil
            else
                self.characterScreen:update()
            end
        end

        if self.spellEditor ~= nil then
            self.spellEditor:update()
            if self.spellEditor.closed then
                self:toggleSpellEditor()
            end
        end
    end

    if self.showPauseMenu then
        self:pauseMenu()
    end

    -- Over the pause menu it was opened from
    if self.showControls then
        Controls.window(function() self:toggleControls() end)
    end

    -- Drawn last so it sits on top of every other menu
    if self.showQuitConfirm then
        self:quitConfirm()
    end
end


function UIHandler:drawTop()
    -- Drawn after Slab, over every window: the item stack held in the character screen, or the tooltip of the hovered item
    if self.characterScreen ~= nil then
        self.characterScreen:drawHeld()
        self.characterScreen:drawTooltip()
    end
    if self.itemBrowser ~= nil then
        self.itemBrowser:drawTooltip()
    end
end


function UIHandler:draw()
    -- In world screen space drawing, called from love.draw after the camera
    if game_state == IN_WORLD_STATE then
        -- Loading a world makes a new player, so the hud follows it
        if self.hud == nil or self.hud.entity ~= Players.localPlayer then
            self.hud = Hud:new(Players.localPlayer)
        end
        self.hud.inventoryOpen = self.characterScreen ~= nil
        self:drawSleep()
        self.hud:draw(Spellbooks.selectedEntry(Players.localPlayer.spellbook))
        Goals.draw(self.hud)
        local boss = map.enemies:boss()
        if boss ~= nil then
            self.hud:drawBoss(boss)
        end
        self:drawToasts()
        if Players.localPlayer:isDead() then
            self:drawDeath()
        end
    end
end


function UIHandler:drawSleep()
    -- The dark over a sleeper's screen, under the bars, and how many are in bed(see world_utils/sleep)
    local asleep, needed, players = Sleep.count()
    if Sleep.dark == 0 and asleep == 0 then
        return
    end
    local w, h = love.graphics.getDimensions()
    love.graphics.push("all")
    love.graphics.setColor(0.02, 0.02, 0.07, Sleep.dark)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(Theme.COLORS.skyText)
    local waiting = asleep < needed
    local count = asleep .. " of " .. players .. " asleep"
    if Players.localPlayer.sleeping ~= nil then
        PixelFont.print(waiting and count .. ", " .. needed .. " needed" or "Sleeping", w / 2, h * 0.3, 4, "center")
        PixelFont.print("Move to get up", w / 2, h * 0.3 + 50, 2, "center")
    elseif asleep > 0 then
        PixelFont.print(count .. (waiting and ", " .. needed .. " needed to skip the night" or ", morning is coming"), w / 2, 84, 2, "center")
    end
    love.graphics.pop()
end


function UIHandler:lostButton()
    local w, h = love.graphics.getDimensions()
    return {x = w / 2 - 160, y = h / 2 + 60, w = 320, h = 60, label = "Main menu"}
end


function UIHandler:drawDeath()
    -- The world darkens, "You died" and the seconds left until the respawn in the middle of the screen
    local w, h = love.graphics.getDimensions()
    love.graphics.push("all")
    love.graphics.setColor(0.05, 0.02, 0.08, 0.55)
    love.graphics.rectangle("fill", 0, 0, w, h)
    Theme.title("You died", w / 2, h / 2 - 90, 6)
    love.graphics.setColor(Theme.COLORS.skyText)
    local player = Players.localPlayer
    local rule = DeathRules.of(map.settings)
    if player.lost then
        -- The end(see world_utils/deathRules)
        PixelFont.print(map.remote and "Your character is lost" or "This world is lost", w / 2, h / 2 + 10, 3, "center")
        Theme.drawButton(self:lostButton())
    else
        PixelFont.print("Back in " .. math.max(1, math.ceil(player.deathTimer)), w / 2, h / 2 + 10, 4, "center")
        if rule.dropsBag then
            PixelFont.print("Your bag lies where you fell", w / 2, h / 2 + 60, 2, "center")
        end
    end
    love.graphics.pop()
end


local TOAST_TIME = 3     -- Seconds a message stays

function UIHandler:drawToasts()
    -- Newest at the top, each fades out over its last second
    local w = love.graphics.getWidth()
    local font = love.graphics.getFont()
    local y = 110
    for i = #self.toasts, 1, -1 do
        local toast = self.toasts[i]
        toast.time = toast.time + love.timer.getDelta()
        if toast.time >= TOAST_TIME then
            table.remove(self.toasts, i)
        else
            local alpha = math.min(1, TOAST_TIME - toast.time)
            local tw = font:getWidth(toast.text) + 24
            love.graphics.push("all")
            local panel = Theme.COLORS.overlay
            Theme.panel(w / 2 - tw / 2, y, tw, font:getHeight() + 14, {panel[1], panel[2], panel[3], panel[4] * alpha},
                toast.color and {toast.color[1], toast.color[2], toast.color[3], alpha} or nil)
            local c = toast.color or {1, 1, 1}
            love.graphics.setColor(c[1], c[2], c[3], alpha)
            love.graphics.print(toast.text, math.floor(w / 2 - font:getWidth(toast.text) / 2), y + 7)
            love.graphics.pop()
            y = y + font:getHeight() + 22
        end
    end
end


function UIHandler:quitConfirm()
    -- Small centered window asking before closing the game
    local w, h = love.graphics.getDimensions()
    local ww, wh = 300, 110
    if self.leavingWorld then
        ww = 360
    end

    Slab.BeginWindow("QuitConfirm", {
        Title = self.leavingWorld and "Main menu" or "Quit",
        AllowMove = false,
        AllowResize = false,
        AutoSizeWindow = false,
        ShowMinimize = false,
        NoSavedSettings = true,
        X = w / 2 - ww / 2,
        Y = h / 2 - wh / 2,
        W = ww,
        H = wh,
    })
        Slab.BeginLayout("QuitConfirmLayout", {
            AlignX = "center",
        })
            if self.leavingWorld then
                -- Worlds only keep what was saved, so leaving offers to save first
                Slab.Text("Save before going to the main menu?")
                Slab.NewLine()
                if Slab.Button("Save and leave") then
                    self:leaveWorld(true)
                end
                Slab.SameLine()
                if Slab.Button("Leave") then
                    self:leaveWorld(false)
                end
            else
                Slab.Text("Are you sure you want to quit?")
                Slab.NewLine()
                if Slab.Button("Quit") then
                    love.event.quit()
                end
            end
            Slab.SameLine()
            if Slab.Button("Cancel") then
                self:closeQuitConfirm()
            end
        Slab.EndLayout()
    Slab.EndWindow()
end


function UIHandler:map()
    -- The minimap window(see ui/minimap)
    self.minimap = self.minimap or Minimap:new()
    self.minimap:update(love.timer.getDelta())
end


return UIHandler