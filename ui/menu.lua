
local Slab = require "libraries.Slab"
local Theme = require "ui.theme"
local Sheet = require "ui.sheet"
local PixelFont = require "ui.pixelFont"
local MenuBackdrop = require "ui.menuBackdrop"
local MultiplayerMenu = require "ui.multiplayerMenu"
local DeathRules = require "world_utils.deathRules"

-- The main menu and the world list are drawn by hand over the menu backdrop(see DrawMenu and DrawPickWorld),
-- Menu and PickWorld run in the Slab frame: they handle the clicks and open the Slab dialogs on top

-- World list
local worlds = nil              -- Saved worlds with what the cards show, read again when it is nil
local scroll = 0                -- Pixels the world list is scrolled down

-- World select dialogs
local worldToDelete = nil       -- World waiting for the delete confirmation
local creatingWorld = false     -- New world name window is open
local newWorldText = ""         -- Name typed for the new world
local focusNameBox = false      -- Gives the name box keyboard focus on the first frame of the new world window
local biomeSize = DEFAULT_BIOME_SIZE    -- Picked biome size, an index in BIOME_SIZES
local deathRule = DEFAULT_DEATH         -- What dying costs in the new world(see world_utils/deathRules)
local friendlyFire = false              -- Whether players' spells hurt each other in the new world(see Players.spares)

local ERROR_COLOR = Theme.COLORS.bad
local NEW_W, NEW_H = 520, 274     -- The new world window
local LABEL_W = 80
local newPage = Sheet:new("NewWorldSheet")


function worldNameOpen()
    -- True while the new world name box is showing(text boxes keep keyboard focus)
    return creatingWorld
end


local function closeNewWorld()
    -- Closing the name box also takes its keyboard focus away, or game keys would stay blocked
    creatingWorld = false
    Slab.SetInputFocus(nil)
end


function closeWorldDialogs()
    -- Closes the delete confirmation or the new world window, true when one was open
    if worldToDelete ~= nil or creatingWorld then
        worldToDelete = nil
        closeNewWorld()
        return true
    end
    return false
end


local function dialogOptions(title, ww, wh)
    -- Small centered window on top of the world list
    local w, h = love.graphics.getDimensions()
    return {
        Title = title,
        AllowMove = false,
        AllowResize = false,
        AutoSizeWindow = false,
        ShowMinimize = false,
        NoSavedSettings = true,
        X = w / 2 - ww / 2,
        Y = h / 2 - wh / 2,
        W = ww,
        H = wh,
    }
end


local function deleteDialog()
    -- Asks before a world is deleted for good
    Slab.BeginWindow("DeleteWorld", dialogOptions("Delete world", 340, 120))
        Slab.BeginLayout("DeleteWorldLayout", {AlignX = "center"})
            Slab.Text("Delete " .. worldToDelete .. "?")
            Slab.Text("This cant be undone.", {Color = ERROR_COLOR})
            Slab.NewLine()
            if Slab.Button("Delete") then
                deleteWorld(worldToDelete)
                worldToDelete = nil
                worlds = nil
            end
            Slab.SameLine()
            if Slab.Button("Cancel") then
                worldToDelete = nil
            end
        Slab.EndLayout()
    Slab.EndWindow()
end


local function newWorldDialog()
    -- Name box for a new world, the world is created and saved right away
    Slab.BeginWindow("NewWorld", dialogOptions("New world", NEW_W, NEW_H))
        local w, h = Sheet.inner(NEW_W, NEW_H)
        newPage:begin(w, h)
        newPage:text("Name", 0, 5)

        -- Biome size, the world saves the width it stands for
        newPage:text("Biomes", 0, 42)
        local sizeW = math.floor((w - LABEL_W + 6) / #BIOME_SIZES) - 6
        for i, size in ipairs(BIOME_SIZES) do
            if newPage:button(size[1], LABEL_W + (i - 1) * (sizeW + 6), 38, sizeW, 28, {selected = biomeSize == i}) then
                biomeSize = i
            end
        end

        -- Friendly fire, saved with the world
        if newPage:check("PvP, players hurt each other", friendlyFire, LABEL_W, 140) then
            friendlyFire = not friendlyFire
        end

        -- What dying costs, with a line that says what the picked one means
        newPage:text("Death", 0, 80)
        local ruleW = math.floor((w - LABEL_W + 6) / #DeathRules.LIST) - 6
        for i, rule in ipairs(DeathRules.LIST) do
            if newPage:button(rule.title, LABEL_W + (i - 1) * (ruleW + 6), 76, ruleW, 28, {selected = deathRule == rule.name}) then
                deathRule = rule.name
            end
        end
        local picked = DeathRules.byName(deathRule)
        newPage:text(newPage:fit(picked.text, w - LABEL_W), LABEL_W, 112, picked.final and ERROR_COLOR or Theme.COLORS.textDim)

        local problem = worldNameProblem(newWorldText)
        if problem ~= nil then
            newPage:text(newPage:fit(problem, w), 0, 172, ERROR_COLOR)
        end
        local half = math.floor((w - 10) / 2)
        local create = newPage:button("Create", 0, h - 34, half, 34, {disabled = problem ~= nil})
        local cancel = newPage:button("Cancel", w - half, h - 34, half, 34)
        newPage:finish()

        -- The name box is Slab's, on top of the page
        Slab.SetCursorPos(newPage.x + LABEL_W, newPage.y + 2, {Absolute = true})
        -- Focus has to be set inside the window the box is in, Slab looks the box up in the current window
        if focusNameBox then
            Slab.SetInputFocus("NewWorldName")
            Slab.SetInputCursorPos(#newWorldText)   -- Cursor after the suggested name, so typing adds to it
            focusNameBox = false
        end
        -- SelectOnFocus selects the suggested name, so typing replaces it
        if Slab.Input("NewWorldName", {Text = newWorldText, ReturnOnText = true, SelectOnFocus = true, W = w - LABEL_W}) then
            newWorldText = Slab.GetInputText()
        end

        if create then
            -- Builds and saves the world, then stays in the world list where it now shows up
            closeNewWorld()
            initVars({biomeWidth = BIOME_SIZES[biomeSize][2], dayLength = DAY_LENGTH,
                friendlyFire = friendlyFire, death = deathRule})      -- New random seed, the generator builds the terrain from it
            saveScene(newWorldText)
            worlds = nil
        elseif cancel then
            closeNewWorld()
        end
    Slab.EndWindow()
end

-- Main menu and world list screens
local GAME_TITLE = GAME_NAME
local MENU_BUTTON_W, MENU_BUTTON_H = 320, 60
local CARD_H = 74
local CARD_GAP = 10
local LIST_W = 760              -- Widest the world list gets
local SCROLL_STEP = 40


local function titleScale(text, maxScale)
    -- Biggest whole scale that fits the screen with a margin
    local w = love.graphics.getWidth()
    return math.max(2, math.min(maxScale, math.floor((w - 80) / PixelFont.width(text, 1))))
end


local function menuButtons()
    -- The buttons of the main menu under the title
    -- Four buttons, moved up on a short window so the last one still fits
    local w, h = love.graphics.getDimensions()
    local step = MENU_BUTTON_H + 16
    local x, y = w / 2 - MENU_BUTTON_W / 2, math.min(h * 0.5, h - 4 * step - 20)
    return {
        play = {x = x, y = y, w = MENU_BUTTON_W, h = MENU_BUTTON_H, label = "Play"},
        multiplayer = {x = x, y = y + step, w = MENU_BUTTON_W, h = MENU_BUTTON_H, label = "Multiplayer"},
        controls = {x = x, y = y + 2 * step, w = MENU_BUTTON_W, h = MENU_BUTTON_H, label = "Controls"},
        quit = {x = x, y = y + 3 * step, w = MENU_BUTTON_W, h = MENU_BUTTON_H, label = "Quit", danger = true},
    }
end


function Menu()
    -- Main menu clicks, drawn by DrawMenu
    Theme.inputBlocked = uihandler.showQuitConfirm or uihandler.showControls
    local buttons = menuButtons()
    if Theme.clicked(buttons.play) then
        worlds = nil
        scroll = 0
        game_state = PICK_WORKD_STATE
    elseif Theme.clicked(buttons.multiplayer) then
        MultiplayerMenu.open()
    elseif Theme.clicked(buttons.controls) then
        uihandler:toggleControls()
    elseif Theme.clicked(buttons.quit) then
        uihandler:openQuitConfirm()
    end
end


function DrawMenu()
    local w, h = love.graphics.getDimensions()
    local scale = titleScale(GAME_TITLE, 8)
    local titleY = h * 0.3 - PixelFont.height(scale) / 2
    MenuBackdrop.draw(w / 2, h * 0.3, math.min(w, h) * 0.32)
    Theme.title(GAME_TITLE, w / 2, titleY, scale)
    love.graphics.setColor(Theme.COLORS.skyText)
    PixelFont.print("Draw runes, shape the world", w / 2, titleY + PixelFont.height(scale) + 18, 2, "center")
    for name, button in pairs(menuButtons()) do
        Theme.drawButton(button)
    end
    -- The version in the corner, so a tester's report says which build it was
    love.graphics.setColor(Theme.COLORS.skyText)
    PixelFont.print("Version " .. GAME_VERSION, w - 16, h - 16 - PixelFont.height(2), 2, "right")
    -- The mods in use(see registry: Mods), and where to read about any that didnt load
    if #MODS > 0 then
        local names = {}
        for i, mod in ipairs(MODS) do
            table.insert(names, mod.name)
        end
        local y = h - 16 - PixelFont.height(2)
        if #MOD_ERRORS > 0 then
            love.graphics.setColor(Theme.COLORS.danger)
            PixelFont.print(#MOD_ERRORS .. " mod problem" .. (#MOD_ERRORS > 1 and "s" or "") .. ", see "
                .. MOD_ERRORS_FILE .. " in the save folder", 16, y, 2, "left")
            y = y - PixelFont.height(2) - 6
        end
        love.graphics.setColor(Theme.COLORS.skyText)
        PixelFont.print("Mods: " .. table.concat(names, ", "), 16, y, 2, "left")
    end
end


local function timeAgo(seconds)
    if seconds < 60 then
        return "just now"
    elseif seconds < 3600 then
        return math.floor(seconds / 60) .. " min ago"
    elseif seconds < 86400 then
        local hours = math.floor(seconds / 3600)
        return hours .. (hours == 1 and " hour ago" or " hours ago")
    end
    local days = math.floor(seconds / 86400)
    return days .. (days == 1 and " day ago" or " days ago")
end


local function biomeLabel(settings)
    -- The size choice the world was made with
    if settings == nil or settings.biomeWidth == nil then
        return ""     -- Its map file cant be read
    end
    for i, size in ipairs(BIOME_SIZES) do
        if size[2] == settings.biomeWidth then
            return size[1] .. " biomes"
        end
    end
    return "Biomes " .. settings.biomeWidth .. " wide"
end


local function readWorlds()
    -- Every valid world folder with its card details, the last played first
    local list = {}
    for i, name in ipairs(love.filesystem.getDirectoryItems(SAVE_FOLDER)) do
        -- A valid world folder has the map and entities files(the players are in their own folders, see playerFolder)
        local folder = SAVE_FOLDER .. "/" .. name
        local mapInfo = love.filesystem.getInfo(folder .. "/" .. MAP_FILENAME)
        local valid = mapInfo ~= nil
            and love.filesystem.getInfo(folder .. "/" .. ENTITIES_FILENAME) ~= nil
        if valid then
            local mapData = readData(folder .. "/" .. MAP_FILENAME) or {}
            local dayLength = mapData.settings and mapData.settings.dayLength or DAY_LENGTH
            table.insert(list, {
                name = name,
                biomes = biomeLabel(mapData.settings),
                death = DeathRules.of(mapData.settings).title,
                day = math.floor((mapData.time or 0) / dayLength) + 1,
                played = mapInfo.modtime or 0,
            })
        end
    end
    table.sort(list, function(a, b) return a.played > b.played end)
    return list
end


local function pickLayout()
    -- Where everything on the world list screen goes, the cards scroll inside the list box
    local w, h = love.graphics.getDimensions()
    local listW = math.min(LIST_W, w - 60)
    local layout = {
        list = {x = w / 2 - listW / 2, y = 150, w = listW, h = h - 150 - 120},
        cards = {},
    }
    local buttonY = h - 95
    layout.newWorld = {x = w / 2 - 230, y = buttonY, w = 220, h = 56, label = "New world"}
    layout.back = {x = w / 2 + 10, y = buttonY, w = 220, h = 56, label = "Back"}

    local list = layout.list
    local contentH = #worlds * (CARD_H + CARD_GAP) + CARD_GAP
    scroll = math.max(0, math.min(scroll, contentH - list.h))
    for i, world in ipairs(worlds) do
        local y = list.y + CARD_GAP + (i - 1) * (CARD_H + CARD_GAP) - scroll
        local card = {x = list.x + CARD_GAP, y = y, w = list.w - CARD_GAP * 2, h = CARD_H, world = world}
        card.delete = {x = card.x + card.w - 112, y = y + CARD_H / 2 - 20, w = 100, h = 40, label = "Delete", small = true, danger = true}
        -- Cards scrolled out of the list box cant be clicked
        local visible = y + CARD_H > list.y and y < list.y + list.h
        card.disabled = not visible
        card.delete.disabled = not visible
        table.insert(layout.cards, card)
    end
    return layout
end


function ScrollWorlds(amount)
    -- Mouse wheel on the world list
    scroll = scroll - amount * SCROLL_STEP
end


function PickWorld()
    -- World list clicks, drawn by DrawPickWorld, the dialogs go on top of it
    if worlds == nil then
        worlds = readWorlds()
    end
    local dialogOpen = worldToDelete ~= nil or creatingWorld
    Theme.inputBlocked = dialogOpen or uihandler.showQuitConfirm or uihandler.showControls
    local layout = pickLayout()

    local mx, my = love.mouse.getPosition()
    local inList = my >= layout.list.y and my <= layout.list.y + layout.list.h
    for i, card in ipairs(layout.cards) do
        -- The delete button sits on the card, it goes first
        if Theme.clicked(card.delete) then
            worldToDelete = card.world.name
        elseif inList and Theme.clicked(card) then
            currentWorld = card.world.name
            loadScene(card.world.name)
            game_state = IN_WORLD_STATE
            return
        end
    end
    if Theme.clicked(layout.newWorld) then
        -- Opens the name window, starting with the next free "World N"
        creatingWorld = true
        newWorldText = newWorldName()
        focusNameBox = true
    elseif Theme.clicked(layout.back) then
        game_state = MENU_STATE
    end

    -- Dialogs on top of the world list
    if worldToDelete ~= nil then
        deleteDialog()
    elseif creatingWorld then
        newWorldDialog()
    end
end


local function drawCard(card, inList)
    local hovered = inList and Theme.hovered(card) and not Theme.hovered(card.delete)
    local C = Theme.COLORS
    Theme.panel(card.x, card.y, card.w, card.h, hovered and C.cardHover or C.panelLight, hovered and C.glow or C.edge, hovered and 1 or 0)

    -- A small rune mark at the left, gold on the hovered card
    local cx, cy = card.x + 36, card.y + card.h / 2
    love.graphics.setColor(hovered and C.gold or C.edge)
    love.graphics.setLineWidth(2)
    love.graphics.circle("line", cx, cy, 18)
    love.graphics.polygon("line", cx, cy - 12, cx + 10, cy + 7, cx - 10, cy + 7)

    local world = card.world
    local textX = card.x + 70
    love.graphics.setColor(hovered and C.gold or C.text)
    PixelFont.print(world.name, textX, card.y + 16, 3)
    love.graphics.setColor(C.textDim)
    local details = "Day " .. world.day .. "  -  " .. world.biomes .. "  -  " .. world.death .. "  -  " .. timeAgo(os.time() - world.played)
    PixelFont.print(details, textX, card.y + 48, 2)

    Theme.drawButton(card.delete)
end


function DrawPickWorld()
    if worlds == nil then
        return
    end
    local w = love.graphics.getWidth()
    MenuBackdrop.draw()
    Theme.title("Choose a world", w / 2, 50, titleScale("Choose a world", 6))

    local layout = pickLayout()
    local list = layout.list
    Theme.panel(list.x, list.y, list.w, list.h)

    local mx, my = love.mouse.getPosition()
    local inList = my >= list.y and my <= list.y + list.h
    love.graphics.setScissor(list.x, list.y + 2, list.w, list.h - 4)
    for i, card in ipairs(layout.cards) do
        if not card.disabled then
            drawCard(card, inList)
        end
    end
    love.graphics.setScissor()

    if #worlds == 0 then
        love.graphics.setColor(Theme.COLORS.textDim)
        PixelFont.print("No worlds yet", w / 2, list.y + list.h / 2 - 20, 3, "center")
        PixelFont.print("Make one with New world", w / 2, list.y + list.h / 2 + 12, 2, "center")
    end

    -- A scroll bar when the list is longer than the box
    local contentH = #worlds * (CARD_H + CARD_GAP) + CARD_GAP
    if contentH > list.h then
        local barH = list.h * list.h / contentH
        local barY = list.y + (list.h - barH) * scroll / (contentH - list.h)
        love.graphics.setColor(Theme.COLORS.edge)
        love.graphics.rectangle("fill", list.x + list.w - 6, barY, 3, barH)
    end

    Theme.drawButton(layout.newWorld)
    Theme.drawButton(layout.back)
    love.graphics.setColor(1, 1, 1, 1)
end

