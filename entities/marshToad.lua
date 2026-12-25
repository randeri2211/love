local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Popups = require "world_utils.popups"
local Elements = require "magic.elements"
local SpellLook = require "magic.spellLook"
local Statuses = require "magic.statuses"
local Sound = require "world_utils.sound"

-- The Marsh Toad(see docs/game-design: Bosses): called with a Bug Trap in its hollow under the marsh(see
-- structures/toadHollow), whose glyph wall teaches Poison once it is beaten. It only moves by leaping and through the mud,
-- rests less under half its health, and uses five attacks:
--   leap: it crouches while a shadow grows where it will land, and the landing shakes the floor around it, jump over
--     that. Two leaps in a row, three below half its health. Low and quick or high and slow, so the jump over
--     it is never the same twice
--   tongue: a line shows where it aims and stops following a moment before the tongue comes. It pulls who it catches to
--     its mouth and bites. A block stops it, and when it catches nobody it stays stuck for TOAD_STUCK_TIME, where
--     the toad cant move and is hurt more. Below half its health it shoots again before it gets stuck
--   bubbles: poison bubbles that drift after the nearest player, any spell pops them. More below half its health
--   gulp: it sucks in air and everyone in front of it with it, whoever comes to its mouth is bitten hard. Walk away from it
--   burrow: it sinks into the mud, where nothing hurts it, bubbles follow its player and stop, and it bursts out there. Below
--     half its health twice in a row
-- Often one attack follows another without a rest, below half its health always(see rest)
local MarshToad = Boss:new()
registerEntity("MarshToad", MarshToad)
MarshToad.entityName = "MarshToad"
MarshToad.displayName = "Marsh Toad"
MarshToad.tellSound = "toadTell"
MarshToad.xpReward = TOAD_XP
MarshToad.lootChoice = {"VenomCore", "ToadboneRod", "LargeToadboneRod", "VenomMote"}     -- See Boss:dropLoot
MarshToad.guides = {"Poison", "Trap", "Weaken", "Focus"}     -- See Boss:giveGuides
MarshToad.resistances = TOAD_RESIST
MarshToad.contactElement = "Poison"
MarshToad.arena, MarshToad.leash = TOAD_ARENA, TOAD_LEASH
MarshToad.ringTime, MarshToad.runeTime = 0.35, 0.12
MarshToad.pushed = BOSS_PUSHED.toad
MarshToad.lowRest = TOAD_LOW_REST
MarshToad.leaveText = "The Marsh Toad sinks back into the bog"

-- Frames from creatures/marshToad.png(tools/partart/toadArt.py makes it), facing right
local SHEET_EMPTY = 0.5             -- Part of a cell over its head while it crouches
local SHEET_CELL = {64, 64}         -- Cell size at the 16 pixel layout, the feet at the bottom middle
local FRAMES = {idle = 1, puff = 2, crouch = 3, leap = 4, mouth = 5, stuck = 6}
local STATE_FRAMES = {crouch = "crouch", land = "crouch", leap = "leap", aim = "puff", tongue = "mouth", reel = "mouth",
    bite = "mouth", stuck = "stuck", blow = "puff",
    swell = "puff", gulp = "mouth", sink = "crouch", burst = "leap"}
local sheet, quad, sinkQuad = nil, nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2.8, TILE_SIZE * 1.9
local REST_TIME = {0.6, 1.1}
local CHAIN_TIME = 0.15             -- Instead of a rest, before an attack that follows right after another
local CHAIN_CHANCE = 0.4            -- Over half health
local LEAP_TELL = 0.7               -- The shadow of a plain leap shows at least this long before it is in the air
local LEAPS = {                     -- Tell and time in seconds, height over the higher of where it starts and lands
    plain = {tell = LEAP_TELL, time = 0.85, height = 5 * TILE_SIZE},
    quick = {tell = 0.45, time = 0.6, height = 2.5 * TILE_SIZE},
    high = {tell = 0.6, time = 1.2, height = 6.8 * TILE_SIZE},
}
local LEAP_KINDS = {"plain", "quick", "high"}
local LAND_TIME = 0.35
local TONGUE_TELL = 0.8
local TONGUE_AGAIN_TELL = 0.55
local TONGUE_LOCK = 0.35            -- Seconds before it shoots that the line stops following
local TONGUE_SPEED = 42 * TILE_SIZE
local TONGUE_WIDTH = 0.5 * TILE_SIZE
local MOUTH_REACH = 1.2 * TILE_SIZE     -- From its mouth, where the tongue pulls someone to
local REEL_TIME = 0.45
local BITE_TELL = 0.35
local BITE_RANGE = 2.2 * TILE_SIZE
local BLOW_TELL = 0.65
local BUBBLE_RADIUS = 0.6 * TILE_SIZE
local BUBBLE_SPEED = 3 * TILE_SIZE      -- A player walks a good bit faster
local BUBBLE_TURN = 1.6             -- How quickly they turn, per second
local BUBBLE_APART = 1.6 * TILE_SIZE
local MOST_BUBBLES = 8
local BUBBLE_SAFE = 0.5             -- Seconds a new one hurts nobody, so standing close isnt an instant hit
local BUBBLE_BURST = 2.5 * TILE_SIZE    -- The others this near go with one that hits, so a cluster only hurts once
local GULP_TELL = 0.65              -- It fills up before it opens its mouth
local GULP_TIME = 2.2
local GULP_PULL = 2 * TILE_SIZE     -- How fast it pulls, a player walks twice that
local GULP_STEP = 0.1               -- Seconds between two pulls
local GULP_REACH = 1.2 * TILE_SIZE  -- From its mouth, who it gets
local SINK_TIME = 0.5
local UNDER_TIME = 1.65             -- Under the floor, the bubbles follow its player until UNDER_LOCK before it comes out
local UNDER_LOCK = 0.85
local UNDER_SPEED = 9 * TILE_SIZE
local BURST_TIME = 0.55
local BURST_RANGE = 1.5 * TILE_SIZE     -- To each side of where it comes out
local BURST_TALL = 3.5 * TILE_SIZE
local AIR_LINES = 46                -- Of the air it sucks in
local ALL_CATEGORIES = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
local VENOM = {elements = {"Poison"}, color = {0.55, 0.85, 0.25}, lookSeed = 4}     -- What its poison looks like(see SpellLook)
local TONGUE = {{0.36, 0.1, 0.18}, {0.82, 0.32, 0.42}, {0.97, 0.56, 0.6}}           -- Outline, flesh, shine


function MarshToad:new(x, y)
    local toad = Entity:new(x, y, TOAD_HP)
    setmetatable(toad, self)
    self.__index = self
    if x == nil or y == nil then
        return toad
    end

    toad.name = "MarshToad"
    toad.movement = Movement(BASE_MOVE_SPEED, 0)
    toad.contactDamage = TOAD_TOUCH
    toad:setup(BODY_W, BODY_H, 4)
    toad.path = nil             -- Its leap: {x1, y1, x2, y2}, the middle of its body at the start and the end
    toad.aimX, toad.aimY = nil, nil         -- The way its tongue goes
    toad.tipX, toad.tipY = nil, nil         -- The end of its tongue while it is out
    toad.caught = nil           -- The player on it
    toad.bubbles = {}           -- {x, y, vx, vy, time}
    toad.chain = 0              -- Attacks left to follow without a rest
    toad.mound = nil            -- Where it comes out of the mud {x, y}, y the floor
    return toad
end


function MarshToad:netState()
    local state = Boss.netState(self)
    state.path = self.path
    state.aim = self.aimX and {self.aimX, self.aimY} or nil
    state.tip = self.tipX and {math.floor(self.tipX), math.floor(self.tipY)} or nil
    state.mound = self.mound and {math.floor(self.mound.x), math.floor(self.mound.y)} or nil
    state.bubbles = {}
    for i, bubble in ipairs(self.bubbles) do
        state.bubbles[i] = {math.floor(bubble.x), math.floor(bubble.y), math.floor(bubble.vx), math.floor(bubble.vy)}
    end
    return state
end


local function numbers(list, count)
    -- What another computer sent as a list of numbers, nil when it isnt one
    if type(list) ~= "table" then
        return nil
    end
    local result = {}
    for i = 1, count do
        result[i] = tonumber(list[i])
        if result[i] == nil then
            return nil
        end
    end
    return result
end


function MarshToad:applyNetState(state)
    Boss.applyNetState(self, state)
    self.path = numbers(state.path, 4)
    local aim, tip = numbers(state.aim, 2), numbers(state.tip, 2)
    self.aimX, self.aimY = aim and aim[1], aim and aim[2]
    self.tipX, self.tipY = tip and tip[1], tip and tip[2]
    local mound = numbers(state.mound, 2)
    self.mound = mound and {x = mound[1], y = mound[2]}
    self.bubbles = {}
    for i, entry in ipairs(type(state.bubbles) == "table" and state.bubbles or {}) do
        local bubble = numbers(entry, 4)
        if bubble ~= nil and i <= MOST_BUBBLES then
            table.insert(self.bubbles, {x = bubble[1], y = bubble[2], vx = bubble[3], vy = bubble[4]})
        end
    end
end


function MarshToad:remoteUpdate(dt)
    Boss.remoteUpdate(self, dt)
    self:setTouch()
    for i, bubble in ipairs(self.bubbles) do     -- On their way until the host says more
        bubble.x, bubble.y = bubble.x + bubble.vx * dt, bubble.y + bubble.vy * dt
    end
end


function MarshToad:mouth()
    local x, y = self.body:getWorldCenter()
    return x + self.side * BODY_W * 0.4, y - BODY_H * 0.12
end


function MarshToad:floorUnder(x, y)
    -- Love y of the first solid block under a point, a few tiles down at most
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    for row = ty, ty + 14 do
        if map:isSolid(tx + map.center.x + 1, map.center.y + 1 - row) then
            return row * TILE_SIZE
        end
    end
    return self.altarY or self:floorY()
end


function MarshToad:inFight(player)
    -- Players it goes after: near its altar
    local px, py = player.body:getWorldCenter()
    return self.altarX == nil or distance(px, py, self.altarX, self.altarY) <= self.leash * TILE_SIZE
end


function MarshToad:isLow()
    return self.hpBar.currentHP < self.hpBar.maxHP / 2
end


function MarshToad:floorFor(x)
    -- The floor it would sit on at x: the highest of the blocks under its body
    local from = (self.altarY or self:floorY()) - 5 * TILE_SIZE
    local floor = math.huge
    for step = -1, 1 do
        floor = math.min(floor, self:floorUnder(x + step * BODY_W * 0.45, from))
    end
    return floor
end


function MarshToad:inHall(x)
    -- The nearest x its body fits at
    if self.altarX == nil then
        return x
    end
    local reach = self.arena * TILE_SIZE - BODY_W / 2 - 4
    return math.max(self.altarX - reach, math.min(self.altarX + reach, x))
end


function MarshToad:croak(name, options)
    local x, y = self.body:getWorldCenter()
    options = options or {}
    options.reach = 1.5
    Sound.at(name, x, y, options)
end


function MarshToad:nextAttack(foe)
    local x, y = self:mouth()
    local px, py = foe.body:getWorldCenter()
    local options = {"leap", "gulp", "burrow"}
    if #self.bubbles < 3 then
        table.insert(options, "blow")
    end
    if distance(x, y, px, py) <= TOAD_TONGUE_RANGE then
        table.insert(options, "tongue")
    end
    local attack = self:pickAttack(options)
    if attack == "leap" then
        self.leaps = self:isLow() and 3 or 2
        self:crouch(foe)
    elseif attack == "tongue" then
        self.lashes = self:isLow() and 1 or 0
        self.state, self.clock = "aim", TONGUE_TELL
        self:croak("toadTell", {pitch = 1.35, volume = 0.6})
        self:aimAt(foe)
    elseif attack == "gulp" then
        self.state, self.clock = "swell", GULP_TELL
        self.side = px < self.body:getX() and -1 or 1
        self:croak("toadTell", {pitch = 0.75})
    elseif attack == "burrow" then
        self.burrows = self:isLow() and 2 or 1
        self:sink()
    else
        self.state, self.clock = "blow", BLOW_TELL
        self.side = px < self.body:getX() and -1 or 1
        self:croak("toadTell")
    end
end


function MarshToad:crouch(foe, kind)
    -- Picks where it lands: on its player, a little the way they are going
    self.leaps = self.leaps - 1
    self.leaping = LEAPS[kind or LEAP_KINDS[love.math.random(#LEAP_KINDS)]]
    self.state, self.clock = "crouch", self.leaping.tell
    local x, y = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local x2 = px + foe.body:getLinearVelocity() * (self.leaping.tell + self.leaping.time) * 0.4
    x2 = self:inHall(x2)
    self.path = {x, y, x2, self:floorFor(x2) - BODY_H / 2}
    self.side = x2 < x and -1 or 1
    self:croak("toadTell", {pitch = 1.1, volume = 0.6})
end


function MarshToad.leapPoint(path, t, height)
    -- Where a leap is at t(0 to 1): evenly across, up over the higher end and down again
    local top = math.min(path[2], path[4]) - height
    local bend = (path[2] + path[4]) / 2 - top
    return path[1] + (path[3] - path[1]) * t, path[2] + (path[4] - path[2]) * t - bend * 4 * t * (1 - t)
end


function MarshToad:setTouch()
    -- In a leap it goes through players and hits them on the way(see hitInAir), so it never comes down on a head. Under the
    -- floor it goes through everything. By its state, so a copy on a joined computer does the same, its player moves there
    local through = (self.state == "leap" or self.state == "burst") and "players" or self.state == "under" and "all" or nil
    if through ~= self.through then
        self.through = through
        if through == "players" then
            self.fixture:setMask(PLAYER_CATEGORY)
        elseif through == "all" then
            self.fixture:setMask(unpack(ALL_CATEGORIES))
        else
            self.fixture:setMask()
        end
    end
end


function MarshToad:sink()
    self.burrows = self.burrows - 1
    self.state, self.clock = "sink", SINK_TIME
    self.contactDamage = 0
    local x = self.body:getWorldCenter()
    self.mound = {x = x, y = self:floorFor(x)}
    self:croak("toadSink")
end


function MarshToad:creep(foe, dt)
    -- Under the floor: after its player, then it stays put a moment before it comes out
    if self.clock > UNDER_LOCK then
        local px = foe.body:getWorldCenter()
        local far = self:inHall(px) - self.mound.x
        self.mound.x = self.mound.x + math.max(-UNDER_SPEED * dt, math.min(UNDER_SPEED * dt, far))
        self.mound.y = self:floorFor(self.mound.x)
    elseif not self.warned then
        self.warned = true
        Sound.at("toadSink", self.mound.x, self.mound.y, {reach = 1.5, pitch = 1.3})
    end
    self.body:setPosition(self.mound.x, self.mound.y + BODY_H / 2 + 8)
    self.body:setLinearVelocity(0, 0)
end


function MarshToad:burst()
    -- Out of the floor, throws up everyone over it
    local x, floor = self.mound.x, self.mound.y
    self.state, self.clock, self.warned = "burst", BURST_TIME, nil
    self:setTouch()
    self.body:setPosition(x, floor - BODY_H / 2 - 1)
    self.body:setLinearVelocity(0, -11 * TILE_SIZE)
    self.mound = nil
    for i = -1, 1 do
        SpellLook.impact(VENOM.elements, VENOM.color, x + i * TILE_SIZE, floor - 8, TILE_SIZE * 1.7)    -- Shows on every computer
    end
    self:croak("toadBurst")
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if math.abs(px - x) <= BURST_RANGE and py > floor - BURST_TALL and py < floor + TILE_SIZE * 1.5 then
            player:damage(TOAD_BURST_DAMAGE, nil, nil, self)
            player:push((px < x and -1 or 1) * 6 * TILE_SIZE, -11 * TILE_SIZE)
        end
    end
end


function MarshToad:gulp(dt)
    -- Small pulls toward its mouth, a push reaches a joined player's own computer(see Entity:push) and fades out
    -- (PUSH_DECAY), so these add up to GULP_PULL. True when it got someone
    self.pullWait = (self.pullWait or 0) - dt
    local mx, my = self:mouth()
    local got = false
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local ahead = (px - mx) * self.side
        if ahead > -TILE_SIZE and distance(mx, my, px, py) <= GULP_REACH then
            got = true
            player:damage(TOAD_GULP_DAMAGE, nil, nil, self)
            player:push(self.side * 12 * TILE_SIZE, -6 * TILE_SIZE)
        elseif self.pullWait <= 0 and ahead > 0 and self:inFight(player) then
            player:push(-self.side * GULP_PULL * PUSH_DECAY * GULP_STEP, 0)
        end
    end
    if self.pullWait <= 0 then
        self.pullWait = GULP_STEP
    end
    if got then
        SpellLook.impact(VENOM.elements, VENOM.color, mx + self.side * TILE_SIZE * 0.7, my, TILE_SIZE * 1.3)
        self:croak("toadBite")
    end
    return got
end


function MarshToad:hitInAir()
    local x, y = self.body:getWorldCenter()
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if math.abs(px - x) <= (BODY_W + player.width) / 2 and math.abs(py - y) <= (BODY_H + player.height) / 2 then
            player:meleeHit(self, TOAD_LEAP_DAMAGE, CONTACT_KNOCKBACK * 1.5)
        end
    end
end


function MarshToad:land()
    -- The floor shakes: whoever stands near it is hurt and thrown back, in the air it goes by under them
    self.state, self.clock = "land", LAND_TIME
    self:setTouch()
    self:croak("toadLand")
    self.path = nil
    local x = self.body:getWorldCenter()
    local floor = self:floorY()
    for i, side in ipairs({-1, 1}) do
        SpellLook.impact(VENOM.elements, VENOM.color, x + side * BODY_W * 0.55, floor - 8, TILE_SIZE * 1.7)    -- Shows on every computer
    end
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if math.abs(px - x) <= TOAD_SHOCK_RANGE and math.abs(py + player.height / 2 - floor) <= TILE_SIZE * 0.6 then
            player:damage(TOAD_SHOCK_DAMAGE, nil, nil, self)
            player:push((px < x and -1 or 1) * 9 * TILE_SIZE, -7 * TILE_SIZE)
        end
    end
end


function MarshToad:aimAt(foe)
    local x = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    self.side = px < x and -1 or 1
    local mx, my = self:mouth()
    local d = math.max(1, distance(mx, my, px, py))
    self.aimX, self.aimY = (px - mx) / d, (py - my) / d
end


function MarshToad:moveTongue(dt)
    -- Shoots on in small steps until it catches someone, meets a block or is as long as it gets
    local mx, my = self:mouth()
    local steps = math.max(1, math.ceil(TONGUE_SPEED * dt / (TILE_SIZE / 4)))
    for i = 1, steps do
        self.tipX = self.tipX + self.aimX * TONGUE_SPEED * dt / steps
        self.tipY = self.tipY + self.aimY * TONGUE_SPEED * dt / steps
        for j, player in ipairs(Players.alive()) do
            local px, py = player.body:getWorldCenter()
            if math.abs(px - self.tipX) <= player.width / 2 + TONGUE_WIDTH / 2
                and math.abs(py - self.tipY) <= player.height / 2 + TONGUE_WIDTH / 2 then
                self:catch(player)
                return
            end
        end
        if map:solidAt(self.tipX, self.tipY) ~= nil or distance(mx, my, self.tipX, self.tipY) >= TOAD_TONGUE_RANGE then
            if (self.lashes or 0) > 0 then
                self.lashes = self.lashes - 1
                self.tipX, self.tipY = nil, nil
                self.state, self.clock = "aim", TONGUE_AGAIN_TELL
                return
            end
            self.state, self.clock = "stuck", TOAD_STUCK_TIME
            Sound.at("toadTongue", self.tipX, self.tipY, {reach = 1.5, pitch = 0.8})
            Popups.add("Stuck", self.tipX, self.tipY - TILE_SIZE, BOSS_COLOR)      -- Shows on every computer
            return
        end
    end
end


function MarshToad:catch(player)
    -- One pull that ends at its mouth: sideways pushes fade out(PUSH_DECAY), this one has gone that far when it did
    -- A push reaches a joined player's own computer(see Entity:push)
    self.caught = player
    self.contactDamage = 0      -- Its touch would knock them away from the bite
    self.state, self.clock = "reel", REEL_TIME
    player:damage(TOAD_TONGUE_DAMAGE, nil, "Poison", self)
    local mx, my = self:mouth()
    local px, py = player.body:getWorldCenter()
    local _, vy = player.body:getLinearVelocity()
    local lift = math.max(-12 * TILE_SIZE, math.min(6 * TILE_SIZE, (my - py) * 3)) - 3 * TILE_SIZE
    player:push((mx + self.side * MOUTH_REACH - px) * PUSH_DECAY, lift - vy)
end


function MarshToad:bite()
    -- Whoever is still at its mouth
    local mx, my = self:mouth()
    self:croak("toadBite")
    SpellLook.impact(VENOM.elements, VENOM.color, mx + self.side * TILE_SIZE * 0.7, my, TILE_SIZE)
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if (px - mx) * self.side > -TILE_SIZE and distance(mx, my, px, py) <= BITE_RANGE then
            player:damage(TOAD_BITE_DAMAGE, nil, nil, self)
            player:push(self.side * 10 * TILE_SIZE, -5 * TILE_SIZE)
        end
    end
end


function MarshToad:blow()
    -- Bubbles out of its mouth, each its own way at first
    local x, y = self:mouth()
    for i = 1, self:isLow() and 5 or 3 do
        if #self.bubbles < MOST_BUBBLES then
            local angle = math.rad(-75 + i * 28 + love.math.random() * 10)
            table.insert(self.bubbles, {x = x + self.side * TILE_SIZE * 0.4, y = y, time = TOAD_BUBBLE_TIME,
                vx = self.side * math.cos(angle) * 6 * TILE_SIZE, vy = math.sin(angle) * 6 * TILE_SIZE})
        end
    end
    self:croak("toadFire")
end


local function nearLine(x, y, x1, y1, x2, y2)
    -- How far a point is from a line between two others
    local dx, dy = x2 - x1, y2 - y1
    local t = math.max(0, math.min(1, ((x - x1) * dx + (y - y1) * dy) / math.max(1, dx * dx + dy * dy)))
    return distance(x, y, x1 + dx * t, y1 + dy * t)
end


function MarshToad.touchesSpell(x, y)
    -- Whether any bullet, area or beam reaches a bubble there. They fly on, a bubble doesnt stop them
    for i, spell in ipairs(spells.spells) do
        local form = spell.instance
        if form.form == "bullet" and form.body ~= nil and not form.body:isDestroyed() then
            local bx, by = form.body:getWorldCenter()
            if distance(x, y, bx, by) <= BUBBLE_RADIUS + form.radius + 6 then
                return true
            end
        elseif form.form == "area" and distance(x, y, form.x, form.y) <= BUBBLE_RADIUS + form:currentRadius() then
            return true
        elseif form.form == "laser" and form.points ~= nil then
            for j = 1, #form.points - 3, 2 do
                if nearLine(x, y, form.points[j], form.points[j + 1], form.points[j + 2], form.points[j + 3]) <= BUBBLE_RADIUS + form.width / 2 then
                    return true
                end
            end
        end
    end
    return false
end


function MarshToad:updateBubbles(dt)
    -- They drift after the nearest player, slower than one walks, and keep off each other. A spell pops one, so does a player
    local alive = Players.alive()
    local popped = {}           -- Where one hit someone
    for i = #self.bubbles, 1, -1 do
        local bubble = self.bubbles[i]
        local near, nx, ny = math.huge, bubble.x, bubble.y
        local hit = nil
        for j, player in ipairs(alive) do
            local px, py = player.body:getWorldCenter()
            local d = distance(bubble.x, bubble.y, px, py)
            if d < near then
                near, nx, ny = d, px, py
            end
            if bubble.time <= TOAD_BUBBLE_TIME - BUBBLE_SAFE and math.abs(px - bubble.x) <= player.width / 2 + BUBBLE_RADIUS * 0.8
                and math.abs(py - bubble.y) <= player.height / 2 + BUBBLE_RADIUS * 0.8 then
                hit = player
            end
        end
        local d = math.max(1, distance(bubble.x, bubble.y, nx, ny))
        local wantX, wantY = (nx - bubble.x) / d * BUBBLE_SPEED, (ny - bubble.y) / d * BUBBLE_SPEED
        for j, other in ipairs(self.bubbles) do
            local apart = distance(bubble.x, bubble.y, other.x, other.y)
            if other ~= bubble and apart < BUBBLE_APART and apart > 0 then
                wantX = wantX + (bubble.x - other.x) / apart * BUBBLE_SPEED
                wantY = wantY + (bubble.y - other.y) / apart * BUBBLE_SPEED
            end
        end
        local turn = math.min(1, dt * BUBBLE_TURN)
        bubble.vx, bubble.vy = bubble.vx + (wantX - bubble.vx) * turn, bubble.vy + (wantY - bubble.vy) * turn
        bubble.x, bubble.y = self:inHall(bubble.x + bubble.vx * dt), bubble.y + bubble.vy * dt
        if self.altarY ~= nil then
            bubble.y = math.min(bubble.y, self.altarY - BUBBLE_RADIUS)
        end
        bubble.time = bubble.time - dt
        local along = false
        for j, spot in ipairs(popped) do
            along = along or distance(spot.x, spot.y, bubble.x, bubble.y) <= BUBBLE_BURST
        end
        if hit ~= nil and not along then
            table.insert(popped, bubble)
            hit:damage(TOAD_BUBBLE_DAMAGE, nil, "Poison", self)
            Statuses.apply(hit, Elements.valuesFor({Poison = TOAD_BUBBLE_POISON}))
        end
        if hit ~= nil or along or bubble.time <= 0 or MarshToad.touchesSpell(bubble.x, bubble.y) then
            table.remove(self.bubbles, i)
            SpellLook.impact(VENOM.elements, VENOM.color, bubble.x, bubble.y, TILE_SIZE * 0.9)      -- Shows on every computer
            Sound.at("toadPop", bubble.x, bubble.y)
        end
    end
end


function MarshToad:rest()
    self.state = "rest"
    if self.chain > 0 then
        self.chain = self.chain - 1
        self.clock = CHAIN_TIME
    else
        self.clock = self:restTime(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
        local health = self.hpBar.currentHP / self.hpBar.maxHP
        self.chain = health < 0.25 and 2 or health < 0.5 and 1 or love.math.random() < CHAIN_CHANCE and 1 or 0
    end
    self.contactDamage = TOAD_TOUCH
    self:setTouch()
    self:letGo()
end


function MarshToad:letGo()
    -- Its tongue is back in, no leap planned
    self.path, self.caught, self.mound, self.warned = nil, nil, nil, nil
    self.aimX, self.aimY, self.tipX, self.tipY = nil, nil, nil, nil
end


function MarshToad:stopAttacks()
    self:letGo()
    self.bubbles = {}
end


function MarshToad:update(dt)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self:fightOver(foe) then
        return
    end
    self:keepLoaded()
    Entity.update(self, dt)
    if self.dying ~= nil then
        return      -- A burn or poison finished it
    end
    groundRay(self)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    self:updateBubbles(dt)

    local x, y = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local _, vy = self.body:getLinearVelocity()
    local state = self.state

    if state == "rest" then
        self.side = px > x and 1 or -1
        if self.clock <= 0 and self.grounded then
            self:nextAttack(foe)
        end
    elseif state == "crouch" then
        if self.clock <= 0 then
            self.path[1], self.path[2] = x, y       -- From where it really is, it may have been shoved
            self.state, self.clock = "leap", self.leaping.time
            self:setTouch()
            self:croak("toadLeap")
        end
    elseif state == "leap" then
        local t = 1 - self.clock / self.leaping.time
        self:hitInAir()
        if t >= 1 then
            self.body:setLinearVelocity(0, 0)
            self:land()
        else
            -- To where the leap is a step from now
            local nx, ny = MarshToad.leapPoint(self.path, math.min(1, t + dt / self.leaping.time), self.leaping.height)
            self.body:setLinearVelocity((nx - x) / dt, (ny - y) / dt)
        end
        return
    elseif state == "land" then
        if self.clock <= 0 then
            if self.leaps > 0 then
                self:crouch(foe)
            else
                self:rest()
            end
        end
    elseif state == "aim" then
        if self.clock > TONGUE_LOCK then
            self:aimAt(foe)
        elseif self.clock <= 0 then
            self.tipX, self.tipY = self:mouth()
            self.state, self.clock = "tongue", 1
            self:croak("toadTongue")
        end
    elseif state == "tongue" then
        self:moveTongue(dt)
    elseif state == "reel" then
        -- They may have left the game on the way
        if self.caught ~= nil and not self.caught.body:isDestroyed() and not self.caught:isDead() then
            self.tipX, self.tipY = self.caught.body:getWorldCenter()
        end
        if self.clock <= 0 then
            self.tipX, self.tipY = nil, nil
            self.state, self.clock = "bite", BITE_TELL
        end
    elseif state == "bite" then
        if self.clock <= 0 then
            self:bite()
            self:rest()
        end
    elseif state == "stuck" then
        if self.clock <= 0 then
            self:rest()
        end
    elseif state == "swell" then
        if self.clock <= 0 then
            self.state, self.clock, self.pullWait = "gulp", GULP_TIME, 0
            self.contactDamage = 0      -- Its mouth is worse than its touch, which would only throw them clear
            self:croak("toadGulp")
        end
    elseif state == "gulp" then
        if self:gulp(dt) then
            self:rest()
        elseif self.clock <= 0 then
            self:rest()
        end
    elseif state == "sink" then
        if self.clock <= 0 then
            self.state, self.clock = "under", UNDER_TIME
            self:setTouch()
            self:creep(foe, dt)
            return
        end
    elseif state == "under" then
        if self.clock <= 0 then
            self:burst()
        else
            self:creep(foe, dt)
        end
        return
    elseif state == "burst" then
        if self.clock <= 0 and self.grounded then
            if self.burrows > 0 then
                self:sink()
                self:setTouch()
            else
                self:rest()
            end
        end
    elseif state == "blow" and self.clock <= 0 then
        self:blow()
        self:rest()
    end
    self.body:setLinearVelocity(self:shove(dt), math.max(vy, 0))      -- Heavy, it slides(see Boss:push)
end


function MarshToad:damage(damage, power, kind, source)
    -- It cant guard itself while its tongue is stuck, and nothing reaches it under the floor
    if self.state == "under" then
        return
    end
    Boss.damage(self, damage * (self.state == "stuck" and TOAD_STUCK_HURT or 1), power, kind, source)
end


function MarshToad:frame()
    if self.dying ~= nil then
        return FRAMES.stuck
    end
    local name = STATE_FRAMES[self.state]
    if name == nil then
        name = math.sin(love.timer.getTime() * 3) > 0.4 and "puff" or "idle"        -- It breathes
    end
    return FRAMES[name]
end


function MarshToad:drawTongue()
    local x1, y1 = self:mouth()
    local x2, y2 = self.tipX, self.tipY
    local length = math.max(1, distance(x1, y1, x2, y2))
    local sag = self.state == "stuck" and 5 or 0        -- It hangs once it is stuck
    -- Squares of two art pixels along it, the outline of all of them under the flesh
    for layer, color in ipairs(TONGUE) do
        love.graphics.setColor(color)
        for at = 0, length, 3 do
            local t = at / length
            local x = x1 + (x2 - x1) * t
            local y = y1 + (y2 - y1) * t + sag * 4 * t * (1 - t)
            local half = (at > length - 9 and 8 or 4) - (layer == 1 and 0 or 2)
            x, y = math.floor(x / 2) * 2, math.floor(y / 2) * 2
            if layer == 3 then
                love.graphics.rectangle("fill", x - 2, y - half, 4, 2)
            else
                love.graphics.rectangle("fill", x - half, y - half, half * 2, half * 2)
            end
        end
    end
end


function MarshToad:draw()
    local x = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("marshToad", SHEET_CELL[1], SHEET_CELL[2])
    end
    local w, h = SHEET_CELL[1] * ART_UNIT, SHEET_CELL[2] * ART_UNIT
    local bottom = math.floor(self:floorY() + 0.5)
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / self.deathTime) or 1
    local q = quad(self:frame(), 1)
    x = math.floor(x + 0.5)
    if self.state == "under" and self.dying == nil then
        return
    elseif self.state == "sink" and self.dying == nil then
        -- Only what is still over the floor of it
        local part = math.max(0.02, math.min(1, self.clock / SINK_TIME)) * (1 - SHEET_EMPTY)
        local qx, qy, qw, qh = q:getViewport()
        sinkQuad = sinkQuad or love.graphics.newQuad(0, 0, 1, 1, sheet)
        sinkQuad:setViewport(qx, qy + qh * SHEET_EMPTY, qw, qh * part)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(sheet, sinkQuad, x + math.sin(love.timer.getTime() * 40), bottom - h * ART_SCREEN * part, 0,
            ART_SCREEN * self.side, ART_SCREEN, w / 2, 0)
        return
    end
    if self.state == "crouch" and self.clock < 0.25 then
        x = x + math.sin(love.timer.getTime() * 50) * 1.5       -- Its legs tense before it goes
    end
    love.graphics.push("all")
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, x, bottom, 0, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
    if (self.flashTime or 0) > 0 then
        local bright = self.state == "stuck" and 0.5 or 0.28
        love.graphics.setBlendMode("add")
        love.graphics.setColor(bright, bright, bright * 0.7, alpha)
        love.graphics.draw(sheet, q, x, bottom, 0, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
        love.graphics.setBlendMode("alpha")
    end
    if self.tipX ~= nil and self.dying == nil then
        self:drawTongue()
    end
    love.graphics.pop()
end


function MarshToad:drawBubbles()
    -- Round skins in steps of an art pixel with venom in them and a shine, wobbling
    for i, bubble in ipairs(self.bubbles) do
        local wobble = math.sin(love.timer.getTime() * 5 + i * 2) * 0.08
        local wide, tall = BUBBLE_RADIUS * (1 + wobble), BUBBLE_RADIUS * (1 - wobble)
        VENOM.lookSeed = 4 + i
        SpellLook.orb(VENOM, bubble.x, bubble.y, 0, 1, BUBBLE_RADIUS * 0.5, 0.75)
        love.graphics.push("all")
        for row = -math.floor(tall / 2) * 2, tall, 2 do
            local half = math.floor(wide * math.sqrt(math.max(0, 1 - (row / tall) ^ 2)) / 2) * 2
            local x, y = math.floor(bubble.x / 2) * 2, math.floor(bubble.y / 2) * 2 + row
            love.graphics.setColor(0.45, 0.9, 0.25, 0.22)
            love.graphics.rectangle("fill", x - half, y, half * 2, 2)
            love.graphics.setColor(0.8, 1, 0.5, 0.9)
            local edge = math.abs(row) > tall - 5 and half or math.min(half, 4)
            love.graphics.rectangle("fill", x - half, y, edge, 2)
            love.graphics.rectangle("fill", x + half - edge, y, edge, 2)
        end
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle("fill", math.floor((bubble.x - wide * 0.45) / 2) * 2, math.floor((bubble.y - tall * 0.55) / 2) * 2, 6, 4)
        love.graphics.pop()
    end
    VENOM.lookSeed = 4
end


function MarshToad:drawMound()
    -- The mud boils where it is under the floor, higher with a line as wide as it reaches once it stays put
    if self.mound == nil then
        return
    end
    local x, floor = self.mound.x, self.mound.y
    local locked = self.state == "under" and self.clock <= UNDER_LOCK
    local ready = locked and 1 - math.max(0, self.clock / UNDER_LOCK) or 0
    if locked then
        love.graphics.push("all")
        love.graphics.setColor(0.75, 1, 0.35, 0.35 + 0.45 * ready)
        love.graphics.rectangle("fill", x - BURST_RANGE, floor - 4, BURST_RANGE * 2, 4)
        love.graphics.pop()
    end
    SpellLook.column(VENOM, x, floor + 3, BURST_RANGE * (locked and 2.2 or 1.5), TILE_SIZE * (locked and 1.1 + 1.2 * ready or 0.8), 1, 0.9)
end


function MarshToad:drawGulp()
    -- Lines of air running into its mouth, wide apart far from it. Thin ones while it still fills up
    if self.state ~= "gulp" and self.state ~= "swell" then
        return
    end
    local mx, my = self:mouth()
    local open = self.state == "gulp"
    local far = self.arena * TILE_SIZE
    local time = love.timer.getTime() * (open and 1.3 or 0.5)
    love.graphics.push("all")
    for i = 1, open and AIR_LINES or AIR_LINES / 3 do
        local spread = (math.sin(i * 127.1) * 43758.5453) % 1
        local along = 1 - (i * 0.618034 + time) % 1         -- 1 far away, 0 in its mouth
        local x = mx + self.side * far * along
        local y = my + (spread * 2 - 1.55) * 3 * TILE_SIZE * along ^ 0.7
        local length = math.floor((4 + 10 * along) * (open and 1 or 0.5)) * 2
        love.graphics.setColor(0.86, 1, 0.7, (open and 0.8 or 0.4) * math.min(1, (1 - along) * 4))
        love.graphics.rectangle("fill", math.floor(x / 2) * 2, math.floor(math.min(y, self:floorY() - 4) / 2) * 2, length, open and 4 or 2)
    end
    love.graphics.pop()
end


function MarshToad:drawTells()
    -- After the light(see Enemies:drawCasting), so the dark doesnt hide them: its bubbles, the shadow of a leap and the
    -- line of its tongue
    if self.dying ~= nil then
        return
    end
    self:drawBubbles()
    self:drawMound()
    self:drawGulp()
    if self.path ~= nil and (self.state == "crouch" or self.state == "leap") then
        local grown = self.state == "leap" and 1 or 1 - math.max(0, math.min(1, self.clock / LEAP_TELL))
        local floor = self.path[4] + BODY_H / 2
        love.graphics.push("all")
        -- How far the floor will shake, and under it the shadow
        love.graphics.setColor(0.75, 1, 0.35, 0.25 + 0.35 * grown)
        love.graphics.rectangle("fill", self.path[3] - TOAD_SHOCK_RANGE * grown, floor - 4, TOAD_SHOCK_RANGE * 2 * grown, 4)
        love.graphics.setColor(0.05, 0.1, 0.02, 0.35 + 0.35 * grown)
        for row = 0, 3 do       -- An ellipse in steps of an art pixel
            local half = BODY_W * 0.5 * (0.5 + 0.5 * grown) * math.sqrt(1 - ((row - 1.5) / 2) ^ 2)
            love.graphics.rectangle("fill", math.floor((self.path[3] - half) / 2) * 2, floor - 10 + row * 3, math.floor(half) * 2, 3)
        end
        love.graphics.pop()
    end
    if self.state == "aim" and self.aimX ~= nil then
        local mx, my = self:mouth()
        local ready = 1 - math.max(0, math.min(1, self.clock / TONGUE_TELL))
        local locked = self.clock <= TONGUE_LOCK
        SpellLook.beam(VENOM, {mx, my, mx + self.aimX * TOAD_TONGUE_RANGE, my + self.aimY * TOAD_TONGUE_RANGE},
            TILE_SIZE * (locked and 0.3 or 0.12), locked and 0.95 or 0.3 + 0.3 * ready)
    end
end


function MarshToad:light(add)
    local x, y = self.body:getWorldCenter()
    if self.mound ~= nil then
        y = self.mound.y - TILE_SIZE
    end
    add(x, y, TOAD_LIGHT, 0.8)
    for i, bubble in ipairs(self.bubbles) do
        add(bubble.x, bubble.y, TOAD_LIGHT, 0.35)
    end
end

return MarshToad
