local Slab = require "libraries.Slab"
local Spellbooks = require "magic.spellbooks"
local Scrolls = require "items.scrolls"
local Building = require "world_utils.building"
local PlayerCasting = require "magic.playerCasting"
local Meals = require "items.meals"
local Potions = require "items.potions"

-- A player's input as one plain table, a command(see docs/multiplayer-step1.md, step 9)
-- The local player's is read from the keyboard and mouse each frame(read), and a player acts only on its command
-- (apply), so a player across the network can later act on a command that came from there instead
-- A command: {left, right, jump, aimUp, aimDown = movement and key aim held, aimX, aimY = the love point aimed at,
-- cast = the cast button held, use = the place button held to cast a held Bound Scroll, place = the place button held
-- to place the selected block at the aim point, keys = {key = true while that quick-cast key is held}}
local PlayerInput = {}

PlayerInput.EMPTY = {keys = {}}     -- Nothing held(a paused game, a player with no input yet)


local function held(key)
    -- A key that is down, unless it is being typed into a text box(the item list filter, a spell name)
    return love.keyboard.isDown(key) and not Slab.IsAnyInputFocused()
end


function PlayerInput.read(who)
    -- The local keyboard and mouse as a command for who
    -- The mouse acts on the world only when it isnt over a window, and a stack in the hand of the character screen
    -- is thrown by a click instead of casting
    -- (while a screen takes clicks in the world they are all its own)
    local overWindow = not Slab.IsVoidHovered() or (uihandler.characterScreen ~= nil and uihandler.characterScreen:marking())
    local holdingStack = uihandler.characterScreen ~= nil and uihandler.characterScreen.held ~= nil
    local free = not overWindow and not holdingStack
    local typing = Slab.IsAnyInputFocused() or uihandler.spellEditor ~= nil
    local keys = {}
    for key in pairs(who.spellbook.quick) do
        keys[key] = not typing and love.keyboard.isDown(key)
    end
    local mx, my = mouseToLove()
    return {
        left = held(LEFT_KEY), right = held(RIGHT_KEY), jump = held(JUMP_KEY),
        aimUp = held(AIM_UP_KEY), aimDown = held(AIM_DOWN_KEY), aimX = mx, aimY = my,
        cast = love.mouse.isDown(CAST_BUTTON) and free,
        use = love.mouse.isDown(PLACE_BUTTON) and free,
        place = love.mouse.isDown(PLACE_BUTTON) and not overWindow,
        keys = keys,
    }
end


local function castInputs(who, command)
    -- Every input that casts(see magic/playerCasting): the cast button with the selected spell, aimed as that spell
    -- is set to, a Bound Scroll in the hotbar with the place button, and every quick-cast key with its spell
    local book = who.spellbook
    local selected = Spellbooks.selectedEntry(book)
    local inputs = {{id = "cast", spell = selected and selected.spell, aim = selected and selected.aim or "mouse",
        pressed = command.cast == true}}
    local scroll = Scrolls.held(who)
    if scroll ~= nil then
        table.insert(inputs, {id = "scroll", spell = scroll, aim = "mouse", pressed = command.use == true})
    end
    for key, id in pairs(book.quick) do
        local entry = Spellbooks.find(book, id)
        if entry ~= nil then
            table.insert(inputs, {id = "key " .. key, spell = entry.spell, aim = entry.aim or "mouse",
                pressed = command.keys ~= nil and command.keys[key] == true})
        end
    end
    return inputs
end


function PlayerInput.apply(who, command, dt)
    -- One frame of a player acting on its command: moving, casting and placing blocks
    -- With no command(the game has the controls, a menu is open) it doesnt move, and every wind-up and held beam stops
    who.command = command or PlayerInput.EMPTY
    if command ~= nil then
        who:update(dt)
    elseif who.body:getGravityScale() == 0 then
        who.body:setLinearVelocity(0, 0)        -- In a lift with a menu open it hangs there, nothing else would stop it
    end
    -- Another player on a joined computer: its casts are shown as the host says(see network/playerSync)
    if who.castsFromHost then
        PlayerCasting.follow(who, dt)
        return
    end
    -- A dead player waits for the respawn, it cant cast or build
    if command == nil or who:isDead() then
        PlayerCasting.update(who, {}, dt)
        return
    end
    PlayerCasting.update(who, castInputs(who, command), dt)

    -- Holding the place button places the selected hotbar block at the aim point, a few a second
    -- (a joined computer's own player only shows its casts, the host does the building)
    who.placeTimer = math.max(0, (who.placeTimer or 0) - dt)
    if not command.place then
        who.eating = nil
    elseif not who.castPreview and (Meals.held(who) ~= nil or Potions.held(who) ~= nil) then
        if not who.eating then      -- One for each press
            who.eating = true
            if Potions.held(who) ~= nil then
                Potions.drink(who)
            else
                Meals.eat(who)
            end
        end
        return
    end
    if command.place and not who.castPreview and who.placeTimer == 0 and command.aimX ~= nil then
        if Building.place(who, command.aimX, command.aimY) then
            who.placeTimer = PLACE_INTERVAL
        end
    end
end

return PlayerInput
