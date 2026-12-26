local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Knowledge = require "magic.knowledge"
local Levels = require "components.stats.levels"
local ElementFx = require "magic.elementFx"
local Popups = require "world_utils.popups"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Weather = require "world_utils.weather"
local Sound = require "world_utils.sound"

-- The Storm Elemental(see docs/game-design: Bosses): called in a thunderstorm by a Lightning Rod in its altar(see
-- blocks/stormAltar), it has no lair, the rod's spot is the middle of its arena. It holds the storm until the fight ends
-- It flies, blocks dont stop it, and uses five attacks, faster and more of each under half its health:
--   strikes: spots on the ground glow under every player and around them, then lightning hits them, a few times over
--     A roof keeps a spot safe, and a Lightning Rod nearby draws one of them: it melts and the elemental is stunned
--   bolts: a cast circle, then a fan of lightning bullets that jump on to other players close by
--   dash: it pulls back along a line through its player, then rushes down it, leaving sparks that hurt for a while
--   web: three lines cross on its player, then lightning runs along them, a few times over. Stand between them
--   clap: it comes down beside its player, the wind pulls everyone in, then thunder bursts around it. Get away from
--     it, afterwards it is spent and hangs low
-- Every player that hurt it learns the Lightning rune when it dies, wherever they are
local StormElemental = Boss:new()
registerEntity("StormElemental", StormElemental)
StormElemental.entityName = "StormElemental"
StormElemental.displayName = "Storm Elemental"
StormElemental.tellSound = "stormTell"
StormElemental.xpReward = STORM_XP
StormElemental.lootChoice = {"StormCore", "FulguriteRod", "LargeFulguriteRod", "StormMote"}     -- See Boss:dropLoot
StormElemental.guides = {"Lightning", "Pierce", "Rebound", "Repeat", "OnHit"}     -- See Boss:giveGuides
StormElemental.summon = "LightningRod"      -- It has no lair to say it(see tools/lootGraph)
StormElemental.resistances = STORM_RESIST
StormElemental.contactElement = nil
StormElemental.holdsStorm = true            -- See Weather.update
StormElemental.teaches = "Lightning"        -- No mage tower does then(see Structures.bossRunes)
StormElemental.arena, StormElemental.leash = STORM_ARENA, STORM_LEASH
StormElemental.ringTime, StormElemental.runeTime = 0.35, 0.15
StormElemental.lowRest = STORM_LOW_REST
StormElemental.pushed, StormElemental.flies = BOSS_PUSHED.storm, true
StormElemental.leaveText = "The Storm Elemental is gone with the wind"

-- Frames from creatures/stormElemental.png(tools/partart/creatureArt.py makes it), facing right
local SHEET_CELL = {64, 64}
local FRAMES = {hoverA = 1, hoverB = 2, cast = 3, dash = 4, stunned = 5}
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 1.8, TILE_SIZE * 2.4
local REST_TIME = {0.8, 1.5}
local STRIKE_WAVES = 3
local STRIKE_TELL = 0.95            -- Seconds a spot glows before it is hit
local STRIKE_WIDTH = 1.3 * TILE_SIZE    -- How far to a side of its spot a strike hits
local STRIKE_TALL = 2.5 * TILE_SIZE     -- How far over the ground
local AIM_TIME = 1                -- Pulled back before a dash
local DASH_TIME = 0.6
local TRAIL_STEP = 0.9 * TILE_SIZE  -- Between two sparks of the trail
local TRAIL_TIME = 2.2
local TRAIL_REACH = 0.9 * TILE_SIZE
local TRAIL_HIT_TIME = 0.5          -- Between two hits of the trail on a player
local BOLT_FAN = math.rad(16)
local DASH_AGAIN_TIME = 0.8         -- The tell of its second dash, under half health
local WEB_REACH = 6 * TILE_SIZE     -- How far its lines go from where they cross
local WEB_LINES = {math.rad(42), math.rad(90), math.rad(138)}   -- Room for a player between them on the ground
local WEB_TILT = math.rad(5)        -- Off these by up to this
local WEB_WIDTH = 0.35 * TILE_SIZE  -- How far beside a line it still hits
local WEB_TIME = 0.35               -- Seconds the lightning runs
local WEB_GROW = 0.3                -- Seconds the lines take to come out
local CLAP_BESIDE = 4.5 * TILE_SIZE -- From its player when it comes down for a clap
local CLAP_COME = 0.6               -- Seconds it takes to get there, the wind starts after
local CLAP_SHOW = 0.45              -- Seconds the thunder shows
local PULL_STEP = 0.1               -- Seconds between two gusts
local SPARK = {elements = {"Lightning"}, color = {1, 0.9, 0.35}, lookSeed = 0}      -- What its lightning looks like(see SpellLook)
local RUSH = {elements = {"Lightning"}, color = {1, 0.9, 0.35}, lookSeed = 7, look = {3, 0, 0, 0, 0, 0, 1}}     -- Around it in a dash


function StormElemental:new(x, y)
    local storm = Entity:new(x, y, STORM_HP)
    setmetatable(storm, self)
    self.__index = self
    if x == nil or y == nil then
        return storm
    end

    storm.name = "StormElemental"
    storm.movement = Movement(STORM_SPEED, 0)
    storm.contactDamage = STORM_TOUCH
    storm.shot = Spell:new("Bullet", {"Lightning", "Speed", "Damage", false, false, false})
    storm.shot.castSound = "stormFire"
    storm:setup(BODY_W, BODY_H, 2)
    storm.body:setGravityScale(0)
    storm.fixture:setMask(BLOCKS_CATEGORY, ITEM_CATEGORY)       -- Wind, blocks dont hold it
    storm.marks, storm.trail = {}, {}       -- Spots about to be struck {x, y}, sparks left by a dash {x, y, time}
    storm.fighters = {}         -- Names of the players that hurt it
    storm.links = {}            -- Lines of its web {x1, y1, x2, y2}
    storm.trailHits = {}        -- Player -> seconds until the trail can hurt them again
    return storm
end


function StormElemental:netState()
    local state = Boss.netState(self)
    state.marks, state.trail = {}, {}
    for i, mark in ipairs(self.marks) do
        state.marks[i] = {math.floor(mark.x), math.floor(mark.y)}
    end
    for i, spark in ipairs(self.trail) do
        state.trail[i] = {math.floor(spark.x), math.floor(spark.y), spark.time}
    end
    state.links = {}
    for i, link in ipairs(self.links) do
        state.links[i] = {math.floor(link[1]), math.floor(link[2]), math.floor(link[3]), math.floor(link[4])}
    end
    state.aim = self.aimX and {self.aimX, self.aimY} or nil
    return state
end


local function points(list, most)
    -- What another computer sent as spots, only the ones that are numbers
    local result = {}
    for i, entry in ipairs(type(list) == "table" and list or {}) do
        local x, y = type(entry) == "table" and tonumber(entry[1]), type(entry) == "table" and tonumber(entry[2])
        if x and y and i <= most then
            table.insert(result, {x = x, y = y, time = tonumber(entry[3]) or 0})
        end
    end
    return result
end


function StormElemental:applyNetState(state)
    Boss.applyNetState(self, state)
    self.marks, self.trail = points(state.marks, 40), points(state.trail, 60)
    self.links = {}
    for i, entry in ipairs(type(state.links) == "table" and state.links or {}) do
        local link = {}
        for j = 1, 4 do
            link[j] = type(entry) == "table" and tonumber(entry[j]) or nil
        end
        if #link == 4 and i <= 12 then
            table.insert(self.links, link)
        end
    end
    local aim = points({state.aim}, 1)[1]
    self.aimX, self.aimY = aim and aim.x, aim and aim.y
end


function StormElemental:remoteUpdate(dt)
    Boss.remoteUpdate(self, dt)
    self.body:setGravityScale(0)
end


function StormElemental:castCirclePosition()
    local x, y = self.body:getWorldCenter()
    return x + self.side * TILE_SIZE, y
end


function StormElemental:castOrigin()
    return self:castCirclePosition()
end


function StormElemental:nextAttack(foe)
    local attack = self:pickAttack({"strikes", "bolts", "dash", "web", "clap"})
    if attack == "strikes" then
        self.wave = 0
        self.drawn = false      -- One rod a time
        self:markSpots()
    elseif attack == "bolts" then
        self:startCast(self.shot, "bolts")
    elseif attack == "web" then
        self.wave = 0
        self:spinWeb(foe)
    elseif attack == "clap" then
        local x = self.body:getWorldCenter()
        local px, py = foe.body:getWorldCenter()
        self.spotX, self.spotY = px + (x < px and -1 or 1) * CLAP_BESIDE, py - TILE_SIZE * 1.4
        self.state, self.clock, self.gust = "gather", STORM_CLAP_TELL, 0
        self.contactDamage = 0      -- The wind pulls players into it, that isnt their fault
        Sound.at("stormGather", x, py, {reach = 1.5})
    else
        self.dashes = self:isLow() and 2 or 1
        self:aimDash(foe, AIM_TIME)
    end
end


function StormElemental:isLow()
    return self.hpBar.currentHP < self.hpBar.maxHP / 2
end


function StormElemental:waves()
    -- How many times over it strikes or spins its web
    return STRIKE_WAVES + (self:isLow() and 1 or 0)
end


function StormElemental:aimDash(foe, tell)
    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local d = math.max(1, distance(x, y, px, py))
    self.dashes = self.dashes - 1
    self.aimX, self.aimY = (px - x) / d, (py - y) / d
    self.side = self.aimX < 0 and -1 or 1
    self.state, self.clock = "aim", tell
end


function StormElemental:spinWeb(foe)
    -- Three lines that cross on its player, every second time where they are going. They end at the ground
    self.wave = self.wave + 1
    self.state, self.clock = "web", STORM_WEB_TELL
    self.linked = {}
    local px, py = foe.body:getWorldCenter()
    px = px + (self.wave % 2 == 0 and foe.body:getLinearVelocity() * STORM_WEB_TELL * 0.6 or 0)
    local floor = Weather.groundUnder(math.floor(px / TILE_SIZE), math.floor(py / TILE_SIZE)) * TILE_SIZE
    self.links = {}
    for i, line in ipairs(WEB_LINES) do
        local angle = line + (love.math.random() * 2 - 1) * WEB_TILT
        local dx, dy = math.cos(angle), -math.sin(angle)
        local down = math.max(0, math.min(WEB_REACH, (floor - py) / -dy))
        self.links[i] = {px + dx * WEB_REACH, py + dy * WEB_REACH, px - dx * down, py - dy * down}
    end
end


local function besideLine(x, y, link)
    -- How far a point is from a line of the web
    local dx, dy = link[3] - link[1], link[4] - link[2]
    local t = ((x - link[1]) * dx + (y - link[2]) * dy) / math.max(1, dx * dx + dy * dy)
    t = math.max(0, math.min(1, t))
    return distance(x, y, link[1] + dx * t, link[2] + dy * t)
end


function StormElemental:webHits()
    -- Everyone on a line, once a web: their head, middle or feet
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local reach = WEB_WIDTH + player.width / 2
        for j, link in ipairs(self.linked[player] and {} or self.links) do
            for k = -1, 1 do
                if not self.linked[player] and besideLine(px, py + k * player.height * 0.35, link) <= reach then
                    self.linked[player] = true
                    player:damage(STORM_WEB_DAMAGE, nil, "Lightning", self)
                end
            end
        end
    end
end


function StormElemental:pullIn(dt)
    -- The wind before a clap: a gust at a time, they add up to STORM_CLAP_PULL
    -- A push reaches a joined player's own computer(see Entity:push)
    self.gust = self.gust - dt
    if self.gust > 0 then
        return
    end
    self.gust = PULL_STEP
    local x = self.body:getWorldCenter()
    for i, player in ipairs(Players.alive()) do
        local px = player.body:getWorldCenter()
        local away = math.abs(px - x)
        if away > TILE_SIZE and away < STORM_CLAP_RADIUS * 1.5 * TILE_SIZE then
            player:push((px < x and 1 or -1) * STORM_CLAP_PULL * TILE_SIZE * PUSH_DECAY * PULL_STEP, 0)
        end
    end
end


function StormElemental:clap()
    -- Thunder around it, and a bolt from the clouds into it
    local x, y = self.body:getWorldCenter()
    Weather.strike(x, y)
    SpellLook.impact(SPARK.elements, SPARK.color, x, y, TILE_SIZE * 2.2)      -- Shows on every computer
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if distance(px, py, x, y) <= STORM_CLAP_RADIUS * TILE_SIZE then
            player:damage(STORM_CLAP_DAMAGE, nil, "Lightning", self)
            player:push((px < x and -1 or 1) * 9 * TILE_SIZE, -5 * TILE_SIZE)
        end
    end
end


function StormElemental:markSpots()
    -- The next strikes: under every player near the fight, led by how they move, and beside them
    self.wave = self.wave + 1
    self.state, self.clock = "strikes", STRIKE_TELL
    self.marks = {}
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if distance(px, py, self.altarX or px, self.altarY or py) <= self.leash * TILE_SIZE then
            local vx = player.body:getLinearVelocity()
            local lead = self.wave % 2 == 0 and vx * STRIKE_TELL * 0.8 or 0
            local gap = (3 + love.math.random() * 2) * TILE_SIZE
            for j, x in ipairs({px + lead, px + lead - gap, px + lead + gap}) do
                local tx = math.floor(x / TILE_SIZE)
                local row = Weather.groundUnder(tx, math.floor(py / TILE_SIZE))
                table.insert(self.marks, {x = x, y = row * TILE_SIZE})
            end
        end
    end
end


function StormElemental:rodNear(x, y)
    -- A Lightning Rod under the open sky within STORM_ROD_RANGE of a point, the nearest
    local best, bestDistance = nil, STORM_ROD_RANGE * TILE_SIZE
    for block in pairs(map.tickers) do
        if block.name == "LightningRod" then
            local rx, ry = block:tip()
            local d = distance(x, y, rx, ry)
            if d <= bestDistance and Weather.openSky(block:tile2d()) then
                best, bestDistance = block, d
            end
        end
    end
    return best
end


function StormElemental:strike()
    -- Lightning comes down on every spot. A rod near one of them takes that one, and it goes back through the
    -- elemental: true when that happened
    local grounded = false
    for i, mark in ipairs(self.marks) do
        local rod = not self.drawn and self:rodNear(mark.x, mark.y) or nil
        if rod ~= nil then
            self.drawn, grounded = true, true
            local rx, ry = rod:tip()
            rod:melt()
            ElementFx.bolt(rx, ry, self.body:getWorldCenter())
        else
            Weather.strike(mark.x, mark.y)
            SpellLook.impact(SPARK.elements, SPARK.color, mark.x, mark.y - 6, STRIKE_WIDTH * 1.2)       -- Shows on every computer
            for j, player in ipairs(Players.alive()) do
                local px, py = player.body:getWorldCenter()
                local over = mark.y - (py + player.height / 2)
                if math.abs(px - mark.x) <= STRIKE_WIDTH and over >= -TILE_SIZE / 2 and over <= STRIKE_TALL then
                    player:damage(STORM_STRIKE_DAMAGE, nil, "Lightning", self)
                end
            end
        end
    end
    self.marks = {}
    return grounded
end


function StormElemental:fireBolts(foe)
    local x, y = self:castOrigin()
    local px, py = foe.body:getWorldCenter()
    local angle = math.atan2(py - y, px - x)
    self.castBuilt = true
    local before = #spells.spells
    for i = -1, 1 do
        self.shot.cooldownEnd = nil
        self.shot:shoot(self, x, y, math.cos(angle + i * BOLT_FAN), math.sin(angle + i * BOLT_FAN))
    end
    self.castBuilt = nil
    for i = before + 1, #spells.spells do
        spells.spells[i].instance.damage = STORM_BOLT_DAMAGE
    end
end


function StormElemental:rest()
    self.state = "rest"
    self.clock = self:restTime(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
    self.links = {}
    self.contactDamage = STORM_TOUCH
    self.aimX, self.aimY = nil, nil
end


function StormElemental:stopAttacks()
    self.marks, self.trail, self.links = {}, {}, {}
end


function StormElemental:updateTrail(dt)
    for player, wait in pairs(self.trailHits) do
        self.trailHits[player] = wait > dt and wait - dt or nil
    end
    for i = #self.trail, 1, -1 do
        local spark = self.trail[i]
        spark.time = spark.time - dt
        if spark.time <= 0 then
            table.remove(self.trail, i)
        end
    end
    for i, player in ipairs(#self.trail > 0 and Players.alive() or {}) do
        local px, py = player.body:getWorldCenter()
        for j, spark in ipairs(self.trail) do
            if self.trailHits[player] == nil and distance(px, py, spark.x, spark.y) <= TRAIL_REACH then
                self.trailHits[player] = TRAIL_HIT_TIME
                player:damage(STORM_TRAIL_DAMAGE, nil, "Lightning", self)
            end
        end
    end
end


function StormElemental:hoverSpot(foe)
    -- Where it wants to be between attacks: to a side of its player and over them, inside its arena
    local x = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local side = x < px and -1 or 1
    local tx = px + side * STORM_RANGE * TILE_SIZE
    if self.altarX ~= nil then
        local reach = self.arena * TILE_SIZE
        tx = math.max(self.altarX - reach, math.min(self.altarX + reach, tx))
    end
    return tx, py - STORM_HEIGHT * TILE_SIZE + math.sin(self.walkClock * 2) * TILE_SIZE * 0.6
end


function StormElemental:update(dt)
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
    self.body:setGravityScale(0)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    self.walkClock = self.walkClock + dt
    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end
    self:updateTrail(dt)

    local x, y = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local state = self.state
    local speed = self.movement.maxSpeed
    local wantX, wantY = self:hoverSpot(foe)
    local pull = 2.5            -- How hard it goes to its spot
    if state ~= "aim" and state ~= "dash" and state ~= "stunned" and state ~= "spent" then
        self.side = px > x and 1 or -1
    end

    if state == "rest" then
        if self.clock <= 0 then
            self:nextAttack(foe)
        end
    elseif state == "strikes" then
        pull = 1
        if self.clock <= 0 then
            if self:strike() then
                self.state, self.clock = "stunned", STORM_STUN_TIME
                self.contactDamage = 0
                Popups.add("Grounded", x, y - BODY_H * 0.7, ElementFx.COLORS.Lightning)
            elseif self.wave < self:waves() then
                self:markSpots()
            else
                self:rest()
            end
        end
    elseif state == "bolts" then
        pull = 0
        if self.clock <= 0 then
            self.casting = nil
            self:fireBolts(foe)
            self:rest()
        end
    elseif state == "web" then
        pull = 1
        if self.clock <= 0 then
            self.state, self.clock = "linked", WEB_TIME
            for i, link in ipairs(self.links) do
                ElementFx.bolt(link[1], link[2], link[3], link[4])      -- Shows on every computer
            end
        end
    elseif state == "linked" then
        pull = 0
        self:webHits()
        if self.clock <= 0 then
            if self.wave < self:waves() then
                self:spinWeb(foe)
            else
                self:rest()
            end
        end
    elseif state == "gather" then
        wantX, wantY, pull = self.spotX, self.spotY, 6
        speed = speed * 1.6
        if self.clock <= STORM_CLAP_TELL - CLAP_COME then
            self:pullIn(dt)
        end
        if self.clock <= 0 then
            self:clap()
            self.state, self.clock = "spent", STORM_SPENT_TIME
        end
    elseif state == "spent" then
        wantX, wantY, pull = self.spotX, self.spotY, 2
        if self.clock <= 0 then
            self:rest()
        end
    elseif state == "aim" then
        wantX, wantY, pull = x - self.aimX * TILE_SIZE, y - self.aimY * TILE_SIZE, 1.5
        if self.clock <= 0 then
            self.state, self.clock = "dash", DASH_TIME
            self.contactDamage = STORM_DASH_DAMAGE
            self.lastSpark = nil
        end
    elseif state == "dash" then
        self.body:setLinearVelocity(self.aimX * STORM_DASH_SPEED, self.aimY * STORM_DASH_SPEED)
        if self.lastSpark == nil or distance(x, y, self.lastSpark.x, self.lastSpark.y) >= TRAIL_STEP then
            self.lastSpark = {x = x, y = y, time = TRAIL_TIME}
            table.insert(self.trail, self.lastSpark)
        end
        if self.clock <= 0 then
            if self.dashes > 0 then
                self.contactDamage = STORM_TOUCH
                self:aimDash(foe, DASH_AGAIN_TIME)
            else
                self:rest()
            end
        end
        return
    elseif state == "stunned" then
        -- It sinks to where wands reach it and hangs there
        wantX, wantY = x, (self.altarY or y) - 2 * TILE_SIZE
        pull = 2
        if self.clock <= 0 then
            self:rest()
        end
    end
    local vx, vy = (wantX - x) * pull, (wantY - y) * pull
    local v = math.sqrt(vx * vx + vy * vy)
    if v > speed then
        vx, vy = vx / v * speed, vy / v * speed
    end
    local pushX, pushY = self:shove(dt)
    self.body:setLinearVelocity(vx + pushX, vy + pushY)
end


function StormElemental:damage(damage, power, kind, source)
    -- Who fought it: the caster, an automaton's owner, or whoever set the burn that ticked(see Entity:killer)
    local who = source
    if source == nil then
        who = self.lastHitBy
    elseif source.alliedWithPlayer == true then
        who = source.owner
    end
    if self.dying == nil and Players.isPlayer(who) then
        self.fighters[who.name] = true
    end
    Boss.damage(self, damage, power, kind, source)
end


function StormElemental:wasFoughtBy(player)
    -- Everyone that hurt it, like its rune(see die), it flies far from its altar
    return self.fighters[player.name] == true or Boss.wasFoughtBy(self, player)
end


function StormElemental:die()
    -- The storm's secret goes to everyone that fought it, fallen ones too
    Boss.die(self)
    local color = RUNE_REGISTRY[self.teaches].color
    for i, player in ipairs(Players.all) do
        if self.fighters[player.name] and Knowledge.discover(player.knowledge, self.teaches, "From the Storm Elemental") then
            Levels.gain(player, RUNE_XP)
            local x, y = player.body:getWorldCenter()
            Sound.to(player, "learn")
            Popups.add("Learned " .. self.teaches, x, y - PLAYER_HEIGHT, color)      -- Shows on every computer
            if uihandler ~= nil and player == Players.localPlayer then
                uihandler:toast("You learned the " .. self.teaches .. " rune", color)
            end
        end
    end
end


function StormElemental:frame()
    local state = self.state
    if self.dying ~= nil or state == "stunned" or state == "spent" then
        return FRAMES.stunned
    elseif state == "strikes" or state == "bolts" or state == "web" or state == "linked" or state == "gather" then
        return FRAMES.cast
    elseif state == "aim" or state == "dash" then
        return FRAMES.dash
    end
    return math.floor(love.timer.getTime() * 4) % 2 == 0 and FRAMES.hoverA or FRAMES.hoverB
end


function StormElemental:draw()
    local x, y = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("stormElemental", SHEET_CELL[1], SHEET_CELL[2])
    end
    local w, h = SHEET_CELL[1] * ART_UNIT, SHEET_CELL[2] * ART_UNIT
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / self.deathTime) or 1
    local q = quad(self:frame(), 1)
    local tilt = self.state == "stunned" and math.sin(love.timer.getTime() * 18) * 0.06 or 0
    love.graphics.push("all")
    if self.state == "dash" and self.aimX ~= nil then
        SpellLook.orb(RUSH, x, y, self.aimX, self.aimY, BODY_W * 0.5)
    end
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, math.floor(x + 0.5), math.floor(y + 0.5), tilt, ART_SCREEN * self.side, ART_SCREEN, w / 2, h / 2)
    if (self.flashTime or 0) > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.setColor(0.4, 0.4, 0.2, alpha)
        love.graphics.draw(sheet, q, math.floor(x + 0.5), math.floor(y + 0.5), tilt, ART_SCREEN * self.side, ART_SCREEN, w / 2, h / 2)
    end
    love.graphics.pop()
end


function StormElemental:drawTells()
    -- After the light(see Enemies:drawCasting), so night doesnt hide them: spots about to be struck, the line of a dash
    -- and the sparks it leaves
    if self.dying ~= nil then
        return
    end
    local near = 1 - math.max(0, math.min(1, self.clock / STRIKE_TELL))
    for i, mark in ipairs(self.marks) do
        SpellLook.column(SPARK, mark.x, mark.y, STRIKE_WIDTH * 2, STRIKE_TALL * 1.5, near)
    end
    local x, y = self.body:getWorldCenter()
    if self.state == "aim" and self.aimX ~= nil then
        -- The line it will rush down, stronger the closer it is
        local reach = STORM_DASH_SPEED * DASH_TIME
        local ready = 1 - math.max(0, math.min(1, self.clock / AIM_TIME))
        SpellLook.beam(SPARK, {x, y, x + self.aimX * reach, y + self.aimY * reach}, BODY_W * (0.12 + 0.2 * ready), 0.35 + 0.5 * ready)
    end
    if self.state == "web" then
        -- Its lines come out of their sparks, brighter the closer they are
        local ready = 1 - math.max(0, math.min(1, self.clock / STORM_WEB_TELL))
        local out = math.min(1, ready * STORM_WEB_TELL / WEB_GROW)
        for i, link in ipairs(self.links) do
            local mx, my = link[1] + (link[3] - link[1]) * out, link[2] + (link[4] - link[2]) * out
            SPARK.lookSeed = i * 3.1
            SpellLook.beam(SPARK, {link[1], link[2], mx, my}, 5 + 5 * ready, 0.35 + 0.45 * ready)
            SpellLook.orb(SPARK, link[1], link[2], 0, -1, TILE_SIZE * (0.2 + 0.2 * ready))
        end
    elseif self.state == "linked" then
        for i, link in ipairs(self.links) do
            SPARK.lookSeed = i * 3.1
            SpellLook.beam(SPARK, link, WEB_WIDTH * 2, math.min(1, self.clock / WEB_TIME * 2))
            SpellLook.orb(SPARK, link[1], link[2], 0, -1, TILE_SIZE * 0.45)
        end
    elseif self.state == "gather" then
        -- The wind drawn in: how far the thunder will reach
        local ready = 1 - math.max(0, math.min(1, self.clock / STORM_CLAP_TELL))
        SPARK.lookSeed = 0
        SpellLook.burst(SPARK, x, y, STORM_CLAP_RADIUS * TILE_SIZE * math.min(1, ready * 4), 0.12 + 0.3 * ready, true)
    elseif self.state == "spent" and self.clock > STORM_SPENT_TIME - CLAP_SHOW then
        SPARK.lookSeed = 0
        SpellLook.burst(SPARK, x, y, STORM_CLAP_RADIUS * TILE_SIZE, (self.clock - STORM_SPENT_TIME + CLAP_SHOW) / CLAP_SHOW, false)
    end
    for i, spark in ipairs(self.trail) do
        SPARK.lookSeed = i * 1.7
        SpellLook.orb(SPARK, spark.x, spark.y, 0, -1, TRAIL_REACH * 0.42, math.min(1, spark.time / 0.5))
    end
    SPARK.lookSeed = 0
end


function StormElemental:light(add)
    local x, y = self.body:getWorldCenter()
    add(x, y, STORM_LIGHT, 1)
    for i, link in ipairs(self.links) do
        add(link[1], link[2], STORM_LIGHT, self.state == "linked" and 1 or 0.4)
    end
    for i, spark in ipairs(self.trail) do
        if i % 3 == 1 then
            add(spark.x, spark.y, STORM_LIGHT, 0.5)
        end
    end
end

return StormElemental
