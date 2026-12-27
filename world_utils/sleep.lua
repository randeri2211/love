local Players = require "entities.players"
local WorldClock = require "world_utils.worldClock"
local Popups = require "world_utils.popups"

-- Sleeping through the night(see blocks/bedBlock): once half of the players(SLEEP_PART) lie in a bed at night, their
-- screens go dark and it is morning for everyone. Moving, casting, a hit or a broken bed gets a sleeper up
-- who.sleeping = {x, y}, the map cell of the bed it lies in, nil while it is up. The host decides, a joined computer is told
-- who sleeps(see network/stateSync and network/playerSync) and only darkens its own screen
local Sleep = {}

Sleep.onMorning = nil       -- Called when a night was slept through(the host tells its new clock, see network/weatherSync)
-- What a player has that ends at a moment on the world's clock. It moves along with a skipped night, so sleeping neither
-- wastes a meal nor cures the weakness of dying. A mod adds the name of its own, a table with only such moments as numbers
Sleep.TIMERS = {"meal", "potion", "weakness"}

local clock = 0             -- Seconds enough players have been asleep
Sleep.dark = 0              -- How dark this computer's screen is, 0 to 1


function Sleep.count()
    -- How many players sleep, how many have to, and how many there are
    local asleep = 0
    for i, each in ipairs(Players.all) do
        asleep = asleep + (each.sleeping ~= nil and 1 or 0)
    end
    return asleep, math.max(1, math.ceil(#Players.all * SLEEP_PART)), #Players.all
end


local function bedOf(who)
    local block = map:get(who.sleeping.x, who.sleeping.y)
    return block and block.bed and block or nil
end


function Sleep.lieDown(who, bed)
    -- Onto the bed, in a joined computer's own world too
    who.sleeping = {x = bed.x, y = bed.y}
    local block = bedOf(who)
    local x, y = nil, nil
    if block ~= nil then
        x, y = block:standPoint()
    end
    if x ~= nil then
        who.body:setPosition(x, y)
        who.body:setLinearVelocity(0, 0)
    end
end


function Sleep.wake(who)
    who.sleeping = nil
end


function Sleep.try(who, bed)
    -- The host: who used a bed(a block). It lies down, or a word over it says why not. Using it again gets it up
    if who.sleeping ~= nil then
        Sleep.wake(who)
        return
    end
    local refused = nil
    if not WorldClock.isNight() then
        refused = "You can sleep at night"
    elseif map.enemies:boss() ~= nil then
        refused = "Not during a boss fight"
    elseif bed:standPoint() == nil then
        refused = "No room to lie down"
    end
    if refused ~= nil then
        local x, y = who.body:getWorldCenter()
        Popups.add(refused, x, y - PLAYER_HEIGHT * 0.75, BLOCK_COLOR)
        return
    end
    Sleep.lieDown(who, {x = bed.mx, y = bed.my})
end


local function stirs(who)
    -- It wants to do something, any key that moves or casts
    local command = who.command or {}
    if command.left or command.right or command.jump or command.cast or command.place then
        return true
    end
    for key, down in pairs(command.keys or {}) do
        if down then
            return true
        end
    end
    return false
end


function Sleep.morning()
    -- The host: the clock jumps to the next SLEEP_WAKE. Crops grow over it, what players ate and drank waits(see TIMERS)
    local length = WorldClock.dayLength()
    local skipped = (SLEEP_WAKE - WorldClock.phase()) % 1 * length
    map.time = (map.time or 0) + skipped
    for i, each in ipairs(Players.all) do
        for j, name in ipairs(Sleep.TIMERS) do
            for key, value in pairs(each[name] or {}) do
                if type(value) == "number" then
                    each[name][key] = value + skipped
                end
            end
        end
        Sleep.wake(each)
    end
    if Sleep.onMorning ~= nil then
        Sleep.onMorning()
    end
end


function Sleep.update(dt)
    for i, each in ipairs(Players.all) do
        if each.sleeping ~= nil then
            -- A joined computer only gets its own player up, at once, the host sees the same keys
            local own = not map.remote or each == Players.localPlayer
            if own and stirs(each) then
                Sleep.wake(each)
            elseif not map.remote and (each:isDead() or bedOf(each) == nil or not WorldClock.isNight() or map.enemies:boss() ~= nil) then
                Sleep.wake(each)
            end
        end
    end
    local asleep, needed = Sleep.count()
    local enough = asleep >= needed
    clock = enough and clock + dt or 0
    -- Halfway dark while it waits for the others, whoever is up keeps seeing
    local me = Players.localPlayer
    local target = me ~= nil and me.sleeping ~= nil and (enough and 1 or 0.5) or 0
    if Sleep.dark < target then
        Sleep.dark = math.min(target, Sleep.dark + dt / SLEEP_TIME)
    else
        Sleep.dark = math.max(target, Sleep.dark - dt / SLEEP_WAKE_FADE)
    end
    if clock >= SLEEP_TIME and not map.remote then
        clock = 0
        Sleep.morning()
    end
end


function Sleep.reset()
    -- A new world is open
    clock, Sleep.dark = 0, 0
end


function Sleep.draw(who)
    -- In world space: the player on its back in the bed, head on the pillow and the blanket over it
    -- false when it has to be drawn standing(it is up, or its bed isnt here)
    local block = who.sleeping ~= nil and bedOf(who) or nil
    if block == nil then
        return false
    end
    local bx, by, bw, bh = block:box()
    local x, y = who.body:getWorldCenter()
    love.graphics.push()
    love.graphics.translate(bx + bw / 2, by + bh * BED_LIE)
    love.graphics.rotate(-math.pi / 2)
    love.graphics.translate(-x, -y)
    who.anim.actor:Draw()
    love.graphics.pop()
    block:drawBlanket()
    return true
end

return Sleep
