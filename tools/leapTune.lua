local BossFight = require "tools.bossFight"
local Players = require "entities.players"
local KnightLord = require "entities.knightLord"
local WorldClock = require "world_utils.worldClock"

-- Trying the timing of the Knight Lord's sword in his leap: --tune-leap has him leap over the player again and again
-- while keys change the numbers. What fits goes into KnightLord.leapHang and leapSwing(see entities/knightLord)
-- The world has no name, so it is never saved. It wraps the game's own update, draw and keys, nothing in the game knows it
local LeapTune = {}

local SIDE = 5                  -- Tiles beside the player he leaps from and to
local COIL_TIME = 0.6           -- He crouches this long before each one
local STEP = 0.01               -- Seconds a key changes a number by
local SPEEDS = {1, 0.5, 0.25, 0.1}
local BAR = 360                 -- Pixels of the bar that shows a leap

local lord, speed, stopped, frames, copied = nil, 1, false, 0, false
local start = {hang = KnightLord.leapHang, swing = KnightLord.leapSwing}


local function times()
    -- Seconds up, and from the top until he lands
    local rise = math.sqrt(2 * LORD_LEAP_HEIGHT / GRAVITY)
    return rise, rise
end


function LeapTune.numbers()
    return ("leapHang = %.2f, leapSwing = %.2f"):format(KnightLord.leapHang, KnightLord.leapSwing)
end


function LeapTune.key(key)
    -- True when the key was one of these
    local rise, fall = times()
    copied = false
    if key == "up" or key == "down" then
        local hang = KnightLord.leapHang + (key == "up" and STEP or -STEP)
        KnightLord.leapHang = math.max(-rise, math.min(fall, hang))      -- Under 0 it starts down before the top
    elseif key == "left" or key == "right" then
        KnightLord.leapSwing = math.max(0.02, math.min(1, KnightLord.leapSwing + (key == "right" and STEP or -STEP)))
    elseif key == "s" then
        for i, each in ipairs(SPEEDS) do
            if each == speed then
                speed = SPEEDS[i % #SPEEDS + 1]
                break
            end
        end
    elseif key == "space" then
        stopped = not stopped
    elseif key == "." then
        stopped, frames = true, frames + 1
    elseif key == "r" then
        KnightLord.leapHang, KnightLord.leapSwing = start.hang, start.swing
    elseif key == "return" then
        love.system.setClipboardText(LeapTune.numbers())
        print(LeapTune.numbers())
        copied = true
    else
        return false
    end
    return true
end


local function level()
    -- Even ground under all of it, so every landing is the same
    local player = Players.localPlayer
    local tx = math.floor(player.body:getX() / TILE_SIZE)
    local row = math.floor((player.body:getY() + player.height / 2 + 2) / TILE_SIZE)
    for dx = -SIDE - 5, SIDE + 5 do
        for y = row - 10, row + 1 do
            local mx, my = tx + dx + map.center.x + 1, map.center.y + 1 - y
            map:set(mx, my, y >= row and map:newBlock("Dirt", mx, my) or nil)
        end
    end
    manageHitbox()
end


local function place()
    -- Him beside the player on even ground, leaping over them to the other side and back
    local player = Players.localPlayer
    local x, floor = player.body:getX(), player.body:getY() + player.height / 2
    lord = KnightLord:new(x + SIDE * TILE_SIZE, floor - PLAYER_HEIGHT * LORD_SIZE / 2 - 1)
    lord.altarX, lord.altarY = x, floor
    local function target()
        return x + (lord.body:getX() > x and -SIDE or SIDE) * TILE_SIZE
    end
    function lord:turnTo()
        self.side = target() < self.body:getX() and -1 or 1
    end
    function lord:rest()
        self.state, self.clock = "crouch", COIL_TIME
    end
    function lord:leap()
        self.spot = target()
        KnightLord.leap(self)
    end
    lord:rest()
    map.enemies:addEnemy(lord)
end


local function draw()
    local rise, fall = times()
    local leap = rise + fall
    local spare = fall - KnightLord.leapHang - KnightLord.leapSwing
    local lines = {
        ("Up / Down: the sword waits %.2f s after the top"):format(KnightLord.leapHang),
        ("Left / Right: it takes %.2f s to come down"):format(KnightLord.leapSwing),
        spare >= -0.001 and ("It is down %.2f s before he lands"):format(math.max(0, spare))
            or ("It is still %.2f s from down when he lands"):format(-spare),
        "",
        ("S: speed %d%%"):format(speed * 100),
        stopped and "Space: go on     . : one step" or "Space: stop",
        copied and "Copied: " .. LeapTune.numbers() or "Enter: copy the numbers     R: start over",
    }
    local font = love.graphics.getFont()
    local line, x, y = font:getHeight() + 4, 24, 150
    love.graphics.push("all")
    love.graphics.setColor(0.05, 0.05, 0.1, 0.85)
    love.graphics.rectangle("fill", x - 12, y - 12, 480, #lines * line + 60)
    love.graphics.setColor(1, 1, 1, 1)
    for i, text in ipairs(lines) do
        love.graphics.print(text, x, y + (i - 1) * line)
    end
    -- One leap from the jump to the landing: the top is the white line, the sword comes down in the red part
    local bar = y + #lines * line + 8
    love.graphics.setColor(0.25, 0.25, 0.35, 1)
    love.graphics.rectangle("fill", x, bar, BAR, 14)
    local from = math.max(0, math.min(leap, rise + KnightLord.leapHang))
    local to = math.max(from, math.min(leap, rise + KnightLord.leapHang + KnightLord.leapSwing))
    love.graphics.setColor(0.85, 0.25, 0.2, 1)
    love.graphics.rectangle("fill", x + from / leap * BAR, bar, (to - from) / leap * BAR, 14)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.rectangle("fill", x + rise / leap * BAR, bar - 3, 2, 20)
    if lord.state == "leap" then
        local now = math.max(0, math.min(1, (lord.leapTime - lord.clock) / leap))
        love.graphics.setColor(1, 0.85, 0.3, 1)
        love.graphics.rectangle("fill", x + now * BAR - 2, bar - 5, 4, 24)
    end
    love.graphics.pop()
end


function LeapTune.start()
    SPAWNING = false
    local ok, problem = BossFight.flatWorld()
    if not ok then
        return false, problem
    end
    map.time = WorldClock.dayLength() / 2       -- Noon
    level()
    place()
    local update, drawGame, keypressed = love.update, love.draw, love.keypressed
    function love.update(dt)
        local player = Players.localPlayer
        player.hpBar.currentHP = player.hpBar.maxHP
        update(stopped and (frames > 0 and TICK or 0) or dt * speed)
        frames = math.max(0, frames - 1)
    end
    function love.draw()
        drawGame()
        if game_state == IN_WORLD_STATE then
            draw()
        end
    end
    function love.keypressed(key, ...)
        if game_state ~= IN_WORLD_STATE or not LeapTune.key(key) then
            keypressed(key, ...)
        end
    end
    return true
end

return LeapTune
