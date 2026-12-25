local Slab = require "libraries.Slab"
local Theme = require "ui.theme"
local Sheet = require "ui.sheet"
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
local FORM_W, FORM_H = 900, 290
local LABEL_W, ROW_H = 90, 34     -- What a row is called, and the height of one
local page = Sheet:new("MultiplayerSheet")
local ERROR_COLOR = Theme.COLORS.bad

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
    -- Who you are and whether you host or join on the left, the details on the right
    local w = love.graphics.getWidth()
    Slab.BeginWindow("Multiplayer", {
        Title = "", X = math.floor(w / 2 - FORM_W / 2), Y = 160, W = FORM_W, H = FORM_H,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local pageW, pageH = Sheet.inner(FORM_W, FORM_H)
        local boxes = {}        -- The text boxes are Slab's, on top of the page: {id, field, x, y, w}
        local function box(id, field, label, x, y, width)
            page:text(label, x, y + 3)
            table.insert(boxes, {id, field, x + LABEL_W, y, width - LABEL_W})
            return y + ROW_H
        end
        page:begin(pageW, pageH)
        local leftW = math.floor((pageW - 32) / 2)
        local x = leftW + 32
        local y = box("MultiplayerName", "name", "Name", 0, page:heading("You", 0, 0, leftW) + 4, leftW)
        y = page:heading("What to do", 0, y + 8, leftW) + 4
        local half = math.floor((leftW - 8) / 2)
        for i, mode in ipairs({{"host", "Host a world"}, {"join", "Join a world"}}) do
            if page:button(mode[2], (i - 1) * (half + 8), y, half, 34, {selected = form.mode == mode[1]}) and form.mode ~= mode[1] then
                form.mode, status = mode[1], nil
                Slab.SetInputFocus(nil)     -- The box being typed in may go away
            end
        end

        if form.mode == "host" then
            y = page:heading("Your world", x, 0, leftW) + 4
            page:text("World", x, y + 4)
            if #worlds == 0 then
                page:text("None yet, make one with Play", x + LABEL_W, y + 4, ERROR_COLOR)
            else
                local step = page:pick(form.world or worlds[1], x + LABEL_W, y, leftW - LABEL_W)
                if step ~= 0 then
                    local at = 1
                    for i, name in ipairs(worlds) do
                        at = name == form.world and i or at
                    end
                    form.world = worlds[(at - 1 + step) % #worlds + 1]
                end
            end
            y = y + ROW_H
            page:text("Players", x, y + 4)
            form.maxPlayers = math.max(2, math.min(MAX_PLAYERS, form.maxPlayers + page:pick("up to " .. form.maxPlayers, x + LABEL_W, y, leftW - LABEL_W)))
            y = box("HostPort", "hostPort", "Port", x, y + ROW_H, leftW)
            if page:check("Open the port on your router", form.forward, x, y + 4) then
                form.forward = not form.forward
            end
        else
            y = box("JoinAddress", "address", "Address", x, page:heading("Your friend's world", x, 0, leftW) + 4, leftW)
            y = box("JoinPort", "joinPort", "Port", x, y, leftW)
            page:wrapped("The address the host sees, or their internet address when they are elsewhere", x, y + 4, leftW, Theme.COLORS.textDim)
        end

        if status ~= nil then
            page:wrapped(status[1], 0, pageH - Sheet.LINE * 2 - 4, pageW - 220, status[2] and Theme.COLORS.gold or ERROR_COLOR)
        end
        local go = page:button(form.mode == "host" and "Host" or "Join", pageW - 200, pageH - 38, 200, 38)
        page:finish()
        for i, b in ipairs(boxes) do
            Slab.SetCursorPos(page.x + b[3], page.y + b[4], {Absolute = true})
            if Slab.Input(b[1], {Text = form[b[2]], ReturnOnText = true, W = b[5]}) then
                form[b[2]] = Slab.GetInputText()
            end
        end
        if go then
            send()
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
