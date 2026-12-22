local Slab = require "libraries.Slab"
local Theme = require "ui.theme"
local PixelFont = require "ui.pixelFont"
local MenuBackdrop = require "ui.menuBackdrop"
local Net = require "network.net"

-- The multiplayer screen(see docs/multiplayer-network.md, milestone 2): your name, then hosting one of your worlds or
-- joining someone else's. Host and Join check the form, remember it and start the game(MultiplayerMenu.start, set
-- to network/session's by main); while joining the screen says what the connection is doing, with a Cancel button
-- Drawn like the other menu screens over the menu backdrop(see ui/menu), the form is a Slab window on top so its
-- boxes can be typed into
local MultiplayerMenu = {}

MultiplayerMenu.request = nil   -- What Host or Join last asked for: {mode, name, world or address, port, maxPlayers}

local NAME_MAX = 16             -- Letters in a player name, it is also their save folder(see playerFolder)
local FORM_W, FORM_H = 460, 460
local ERROR_COLOR = {1, 0.4, 0.4, 1}

local form = nil                -- What is typed, read from the save folder the first time the screen opens
local worlds = nil              -- Saved worlds a host can pick, read again each time the screen opens
local status = nil              -- {text, good} under the buttons after Host or Join
local joining = false           -- A join was started from here and hasnt got in or failed yet
MultiplayerMenu.start = nil     -- fn(request) returns ok, problem: starts what the request asks for


local function defaults()
    return {name = "Player", mode = "host", world = nil, hostPort = tostring(DEFAULT_PORT),
        forward = true, maxPlayers = DEFAULT_MAX_PLAYERS, address = "localhost", joinPort = tostring(DEFAULT_PORT)}
end


local function loadForm()
    -- What was typed last time(saves/../multiplayer), the defaults for anything missing
    local saved = readData(MULTIPLAYER_FILE) or {}
    local loaded = defaults()
    for key, value in pairs(loaded) do
        if type(saved[key]) == type(value) or (value == nil and type(saved[key]) == "string") then
            loaded[key] = saved[key]
        end
    end
    if type(saved.world) == "string" then
        loaded.world = saved.world
    end
    return loaded
end


local function readWorldNames()
    -- Every saved world, by name
    local names = {}
    for i, name in ipairs(love.filesystem.getDirectoryItems(SAVE_FOLDER)) do
        if hasSave(name) then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end


local function portProblem(text)
    local port = tonumber(text)
    if port == nil or port ~= math.floor(port) or port < 1024 or port > 65535 then
        return "The port is a number from 1024 to 65535"
    end
    return nil
end


function MultiplayerMenu.problem(f, worldNames)
    -- Why the form cant be sent, nil when it can
    local name = f.name or ""
    if name:match("^%s*$") then
        return "Type your name"
    elseif #name > NAME_MAX then
        return "Your name is at most " .. NAME_MAX .. " letters"
    elseif name:find("[^%w%-_ ]") then
        return "Your name can have letters, numbers, spaces, - and _"
    end
    if f.mode == "host" then
        local found = false
        for i, world in ipairs(worldNames or {}) do
            found = found or world == f.world
        end
        if not found then
            return "Pick one of your worlds to host"
        end
        return portProblem(f.hostPort)
    end
    local address = f.address or ""
    if address:match("^%s*$") then
        return "Type the host's address"
    elseif address:find("%s") then
        return "The address has no spaces"
    end
    return portProblem(f.joinPort)
end


function MultiplayerMenu.requestOf(f)
    -- What Host or Join asks the network layer for
    if f.mode == "host" then
        return {mode = "host", name = f.name, world = f.world, port = tonumber(f.hostPort), maxPlayers = f.maxPlayers,
            forward = f.forward == true}
    end
    return {mode = "join", name = f.name, address = f.address, port = tonumber(f.joinPort)}
end


function MultiplayerMenu.open(message)
    -- From the main menu, or back from a multiplayer game with a message saying why
    form = form or loadForm()
    worlds = readWorldNames()
    if form.world == nil then
        form.world = worlds[1]
    end
    status = message and {message, false} or nil
    joining = false
    game_state = MULTIPLAYER_STATE
end


function MultiplayerMenu.close()
    -- Back to the main menu, the boxes let go of the keyboard
    Slab.SetInputFocus(nil)
    game_state = MENU_STATE
end


local function backButton()
    local w, h = love.graphics.getDimensions()
    return {x = w / 2 - 110, y = h - 95, w = 220, h = 56, label = "Back"}
end


local function input(id, value, width)
    -- A text box, returns what is in it now
    if Slab.Input(id, {Text = value, ReturnOnText = true, W = width or 280}) then
        return Slab.GetInputText()
    end
    return value
end


local function send()
    -- Host or Join: checked, remembered and started(MultiplayerMenu.submit, for tests)
    local problem = MultiplayerMenu.problem(form, worlds)
    if problem ~= nil then
        status = {problem, false}
        return
    end
    writeData(MULTIPLAYER_FILE, form)
    MultiplayerMenu.request = MultiplayerMenu.requestOf(form)
    if MultiplayerMenu.start == nil then
        return
    end
    Slab.SetInputFocus(nil)
    local ok, why = MultiplayerMenu.start(MultiplayerMenu.request)
    if not ok then
        status = {why or "Couldnt start", false}
    elseif MultiplayerMenu.request.mode == "join" then
        status, joining = nil, true
    end
end


function MultiplayerMenu.submit(changes)
    -- Host or Join with these fields changed, as if typed
    for key, value in pairs(changes or {}) do
        form[key] = value
    end
    send()
end


local function connectingWindow()
    -- While joining: what the connection is doing, and Cancel
    local w = love.graphics.getWidth()
    Slab.BeginWindow("MultiplayerJoining", {
        Title = "", X = w / 2 - FORM_W / 2, Y = 140, W = FORM_W, H = 150,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        Slab.Textf(Net.status or "Connecting...", {W = FORM_W - 30, Color = Theme.COLORS.gold})
        Slab.NewLine()
        if Slab.Button("Cancel") then
            Net.stop("Cancelled")
        end
    Slab.EndWindow()
end


local function formWindow()
    local w, h = love.graphics.getDimensions()
    Slab.BeginWindow("Multiplayer", {
        Title = "", X = w / 2 - FORM_W / 2, Y = 140, W = FORM_W, H = FORM_H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        Slab.Text("Your name")
        form.name = input("MultiplayerName", form.name)

        Slab.NewLine()
        if Slab.RadioButton("Host a world", {Index = 1, SelectedIndex = form.mode == "host" and 1 or 2}) then
            form.mode, status = "host", nil
        end
        Slab.SameLine()
        if Slab.RadioButton("Join a world", {Index = 2, SelectedIndex = form.mode == "host" and 1 or 2}) then
            form.mode, status = "join", nil
        end
        Slab.Separator()

        if form.mode == "host" then
            Slab.Text("World")
            if #worlds == 0 then
                Slab.Text("No worlds yet, make one with Play", {Color = ERROR_COLOR})
            elseif Slab.BeginComboBox("HostWorld", {Selected = form.world or "", W = 280}) then
                for i, name in ipairs(worlds) do
                    if Slab.TextSelectable(name, {IsSelected = name == form.world}) then
                        form.world = name
                    end
                end
                Slab.EndComboBox()
            end
            Slab.Text("Port")
            form.hostPort = input("HostPort", form.hostPort, 120)
            if Slab.CheckBox(form.forward, "Open the port to the internet(asks your router)") then
                form.forward = not form.forward
            end
            Slab.Text("Players")
            for i = 2, MAX_PLAYERS do
                if i > 2 then
                    Slab.SameLine()
                end
                if Slab.RadioButton(tostring(i), {Index = i, SelectedIndex = form.maxPlayers}) then
                    form.maxPlayers = i
                end
            end
            Slab.NewLine()
            if Slab.Button("Host") then
                send()
            end
        else
            Slab.Text("Host's address")
            form.address = input("JoinAddress", form.address)
            Slab.Text("Port")
            form.joinPort = input("JoinPort", form.joinPort, 120)
            Slab.NewLine()
            if Slab.Button("Join") then
                send()
            end
        end

        if status ~= nil then
            Slab.NewLine()
            Slab.Textf(status[1], {W = FORM_W - 30, Color = status[2] and Theme.COLORS.gold or ERROR_COLOR})
        end
    Slab.EndWindow()
end


function MultiplayerMenu.update()
    -- Clicks of the screen, drawn by MultiplayerMenu.draw, the form window on top
    Theme.inputBlocked = uihandler.showQuitConfirm or uihandler.showControls
    -- A join that ended without getting in(refused, no answer, cancelled) says why
    if joining and Net.role ~= "client" then
        joining = false
        status = {Net.status or "Couldnt join", false}
    end
    if Theme.clicked(backButton()) then
        if Net.role == "client" then
            Net.stop("Cancelled")
        end
        MultiplayerMenu.close()
        return
    end
    if joining then
        connectingWindow()
    else
        formWindow()
    end
end


function MultiplayerMenu.draw()
    local w = love.graphics.getWidth()
    MenuBackdrop.draw()
    local scale = math.max(2, math.min(6, math.floor((w - 80) / PixelFont.width("Multiplayer", 1))))
    Theme.title("Multiplayer", w / 2, 50, scale)
    Theme.drawButton(backButton())
    love.graphics.setColor(1, 1, 1, 1)
end

return MultiplayerMenu
