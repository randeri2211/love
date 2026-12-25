local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Popups = require "world_utils.popups"
local Elements = require "magic.elements"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Statuses = require "magic.statuses"

-- The Marsh Toad(see docs/game-design: Bosses): called with a Bug Trap in its hollow under the marsh(see
-- structures/toadHollow), whose glyph wall teaches Poison once it is beaten. It only moves by leaping, and uses three
-- attacks:
--   leap: it crouches while a shadow grows where it will land, and the landing shakes the floor around it, jump over
--     that. Two leaps in a row, three below half its health
--   tongue: a line shows where it aims and stops following a moment before the tongue comes. It pulls who it catches to
--     its mouth and bites. A block stops it, and when it catches nobody it stays stuck for TOAD_STUCK_TIME, where
--     the toad cant move and is hurt more
--   spit: a cast circle, then three globs in arcs that leave poison puddles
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
MarshToad.leaveText = "The Marsh Toad sinks back into the bog"

-- Frames from creatures/marshToad.png(tools/partart/toadArt.py makes it), facing right
local SHEET_CELL = {64, 64}         -- Cell size at the 16 pixel layout, the feet at the bottom middle
local FRAMES = {idle = 1, puff = 2, crouch = 3, leap = 4, mouth = 5, stuck = 6}
local STATE_FRAMES = {crouch = "crouch", land = "crouch", leap = "leap", aim = "puff", tongue = "mouth", reel = "mouth",
    bite = "mouth", stuck = "stuck", spit = "puff"}
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2.8, TILE_SIZE * 1.9
local REST_TIME = {0.7, 1.3}
local LEAP_TELL = 0.7               -- The shadow shows at least this long before it is in the air
local LEAP_TIME = 0.85
local LEAP_HEIGHT = 5 * TILE_SIZE   -- Over the higher of where it starts and lands
local LAND_TIME = 0.35
local TONGUE_TELL = 0.8
local TONGUE_LOCK = 0.35            -- Seconds before it shoots that the line stops following
local TONGUE_SPEED = 42 * TILE_SIZE
local TONGUE_WIDTH = 0.5 * TILE_SIZE
local MOUTH_REACH = 1.2 * TILE_SIZE     -- From its mouth, where the tongue pulls someone to
local REEL_TIME = 0.45
local BITE_TELL = 0.35
local BITE_RANGE = 2.2 * TILE_SIZE
local SPIT_SPREAD = 3.5 * TILE_SIZE
local PUDDLE_WIDTH = 1.3 * TILE_SIZE    -- Half of it
local PUDDLE_TICK = 0.7
local MOST_PUDDLES = 24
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
    toad.glob = Spell:new("Bullet", {"Poison", "Gravity", "Speed", false, false, false})
    toad.glob.castSound = "toadFire"
    toad:setup(BODY_W, BODY_H, 4)
    toad.path = nil             -- Its leap: {x1, y1, x2, y2}, the middle of its body at the start and the end
    toad.aimX, toad.aimY = nil, nil         -- The way its tongue goes
    toad.tipX, toad.tipY = nil, nil         -- The end of its tongue while it is out
    toad.caught = nil           -- The player on it
    toad.globs = {}             -- Spit in the air {instance, x, y}, a puddle forms under where each one ends
    toad.puddles = {}           -- {x, y, time}
    toad.puddleHits = {}        -- Player -> seconds until a puddle can poison them again
    return toad
end


function MarshToad:netState()
    local state = Boss.netState(self)
    state.path = self.path
    state.aim = self.aimX and {self.aimX, self.aimY} or nil
    state.tip = self.tipX and {math.floor(self.tipX), math.floor(self.tipY)} or nil
    state.puddles = {}
    for i, puddle in ipairs(self.puddles) do
        state.puddles[i] = {math.floor(puddle.x), math.floor(puddle.y), puddle.time}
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
    self.puddles = {}
    for i, entry in ipairs(type(state.puddles) == "table" and state.puddles or {}) do
        local puddle = numbers(entry, 3)
        if puddle ~= nil and i <= MOST_PUDDLES then
            table.insert(self.puddles, {x = puddle[1], y = puddle[2], time = puddle[3]})
        end
    end
end


function MarshToad:remoteUpdate(dt)
    Boss.remoteUpdate(self, dt)
    self:setAirborne(self.state == "leap")
    for i, puddle in ipairs(self.puddles) do
        puddle.time = puddle.time - dt
    end
end


function MarshToad:mouth()
    local x, y = self.body:getWorldCenter()
    return x + self.side * BODY_W * 0.4, y - BODY_H * 0.12
end


function MarshToad:castOrigin()
    return self:mouth()
end


function MarshToad:castCirclePosition()
    local x, y = self:mouth()
    return x + self.side * TILE_SIZE * 0.5, y - TILE_SIZE * 0.6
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


function MarshToad:nextAttack(foe)
    local x, y = self:mouth()
    local px, py = foe.body:getWorldCenter()
    local options = {"leap", "spit"}
    if distance(x, y, px, py) <= TOAD_TONGUE_RANGE then
        table.insert(options, "tongue")
    end
    local attack = self:pickAttack(options)
    if attack == "leap" then
        self.leaps = self.hpBar.currentHP < self.hpBar.maxHP / 2 and 3 or 2
        self:crouch(foe)
    elseif attack == "tongue" then
        self.state, self.clock = "aim", TONGUE_TELL
        self:aimAt(foe)
    else
        self:startCast(self.glob, "spit")
    end
end


function MarshToad:crouch(foe)
    -- Picks where it lands: on its player, a little the way they are going
    self.leaps = self.leaps - 1
    self.state, self.clock = "crouch", LEAP_TELL
    local x, y = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local x2 = px + foe.body:getLinearVelocity() * LEAP_TELL * 0.5
    if self.altarX ~= nil then
        local reach = self.arena * TILE_SIZE - BODY_W / 2 - 4
        x2 = math.max(self.altarX - reach, math.min(self.altarX + reach, x2))
    end
    -- On the highest of the blocks under its body
    local from = (self.altarY or self:floorY()) - 5 * TILE_SIZE
    local floor = math.huge
    for step = -1, 1 do
        floor = math.min(floor, self:floorUnder(x2 + step * BODY_W * 0.45, from))
    end
    self.path = {x, y, x2, floor - BODY_H / 2}
    self.side = x2 < x and -1 or 1
end


function MarshToad.leapPoint(path, t)
    -- Where a leap is at t(0 to 1): evenly across, up over the higher end and down again
    local top = math.min(path[2], path[4]) - LEAP_HEIGHT
    local bend = (path[2] + path[4]) / 2 - top
    return path[1] + (path[3] - path[1]) * t, path[2] + (path[4] - path[2]) * t - bend * 4 * t * (1 - t)
end


function MarshToad:setAirborne(on)
    -- In a leap it goes through players and hits them on the way(see hitInAir), so it never comes down on a head
    -- A copy on a joined computer does the same, its player moves there(see remoteUpdate)
    if on ~= (self.airborne == true) then
        self.airborne = on
        if on then
            self.fixture:setMask(PLAYER_CATEGORY)
        else
            self.fixture:setMask()
        end
    end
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
    self:setAirborne(false)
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
            self.state, self.clock = "stuck", TOAD_STUCK_TIME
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
    SpellLook.impact(VENOM.elements, VENOM.color, mx + self.side * TILE_SIZE * 0.7, my, TILE_SIZE)
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if (px - mx) * self.side > -TILE_SIZE and distance(mx, my, px, py) <= BITE_RANGE then
            player:damage(TOAD_BITE_DAMAGE, nil, nil, self)
            player:push(self.side * 10 * TILE_SIZE, -5 * TILE_SIZE)
        end
    end
end


function MarshToad:spitGlobs(foe)
    local x, y = self:castOrigin()
    local px, py = foe.body:getWorldCenter()
    local params = self.glob:getParams()
    for i = -1, 1 do
        local dx, dy = Boss.arc(px + i * SPIT_SPREAD - x, py + foe.height / 2 - y, params.speed, GRAVITY * params.gravityScale)
        local before = #spells.spells
        self.glob.cooldownEnd = nil
        self.castBuilt = true
        self.glob:shoot(self, x, y, dx, dy)
        self.castBuilt = nil
        for j = before + 1, #spells.spells do
            table.insert(self.globs, {instance = spells.spells[j].instance, x = x, y = y})
        end
    end
end


function MarshToad:updatePuddles(dt)
    for i = #self.globs, 1, -1 do
        local glob = self.globs[i]
        if glob.instance.body == nil or glob.instance.body:isDestroyed() then
            table.remove(self.globs, i)
            if #self.puddles >= MOST_PUDDLES then
                table.remove(self.puddles, 1)
            end
            table.insert(self.puddles, {x = glob.x, y = self:floorUnder(glob.x, glob.y), time = TOAD_PUDDLE_TIME})
        else
            glob.x, glob.y = glob.instance.body:getWorldCenter()
        end
    end
    for i = #self.puddles, 1, -1 do
        self.puddles[i].time = self.puddles[i].time - dt
        if self.puddles[i].time <= 0 then
            table.remove(self.puddles, i)
        end
    end
    for player, wait in pairs(self.puddleHits) do
        self.puddleHits[player] = wait > dt and wait - dt or nil
    end
    for i, player in ipairs(#self.puddles > 0 and Players.alive() or {}) do
        local px, py = player.body:getWorldCenter()
        local feet = py + player.height / 2
        for j, puddle in ipairs(self.puddles) do
            if self.puddleHits[player] == nil and math.abs(px - puddle.x) <= PUDDLE_WIDTH and math.abs(feet - puddle.y) <= TILE_SIZE * 0.4 then
                self.puddleHits[player] = PUDDLE_TICK
                Statuses.apply(player, Elements.valuesFor({Poison = TOAD_PUDDLE_POISON}))
            end
        end
    end
end


function MarshToad:rest()
    self.state, self.clock = "rest", REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1])
    self.contactDamage = TOAD_TOUCH
    self:letGo()
end


function MarshToad:letGo()
    -- Its tongue is back in, no leap planned
    self.path, self.caught = nil, nil
    self.aimX, self.aimY, self.tipX, self.tipY = nil, nil, nil, nil
end


function MarshToad:stopAttacks()
    self:letGo()
    self.puddles, self.globs = {}, {}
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
    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end
    self:updatePuddles(dt)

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
            self.state, self.clock = "leap", LEAP_TIME
            self:setAirborne(true)
        end
    elseif state == "leap" then
        local t = 1 - self.clock / LEAP_TIME
        self:hitInAir()
        if t >= 1 then
            self.body:setLinearVelocity(0, 0)
            self:land()
        else
            -- To where the leap is a step from now
            local nx, ny = MarshToad.leapPoint(self.path, math.min(1, t + dt / LEAP_TIME))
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
    elseif state == "spit" and self.clock <= 0 then
        self.casting = nil
        self:spitGlobs(foe)
        self:rest()
    end
    self.body:setLinearVelocity(self:shove(dt), math.max(vy, 0))      -- Heavy, it slides(see Boss:push)
end


function MarshToad:damage(damage, power, kind, source)
    -- It cant guard itself while its tongue is stuck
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


function MarshToad:drawTells()
    -- After the light(see Enemies:drawCasting), so the dark doesnt hide them: its puddles, the shadow of a leap and the
    -- line of its tongue
    if self.dying ~= nil then
        return
    end
    for i, puddle in ipairs(self.puddles) do
        SpellLook.column(VENOM, puddle.x, puddle.y + 3, PUDDLE_WIDTH * 2, TILE_SIZE * 0.75, 1, math.max(0, math.min(0.9, puddle.time)))
    end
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
    add(x, y, TOAD_LIGHT, 0.8)
    for i, puddle in ipairs(self.puddles) do
        add(puddle.x, puddle.y - 8, TOAD_LIGHT, 0.35)
    end
end

return MarshToad
