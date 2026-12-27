local Net = require "network.net"
local Players = require "entities.players"
local Player = require "entities.player"
local PlayerInput = require "entities.playerInput"
local WorldSync = require "network.worldSync"
local PixelFont = require "ui.pixelFont"
local MagicCircle = require "magic.magicCircle"
local Spell = require "magic.spell"
local binser = require "libraries.binser.binser"

-- Players moving together(see docs/multiplayer-network.md, step 3)
-- A joined computer moves its own player at once and sends the host its command and where it is, every step
-- The host acts on those commands(casting, building) and takes the position when it is near where that player could be,
-- and sends every computer where every player is a few times a second
-- Between those a computer moves the other players itself with the movement part of their command, so they walk and
-- jump the way they do on the host and the next snapshot only nudges them
local PlayerSync = {}

local sinceSnapshot = 0     -- Host: seconds since the last snapshot went out
local sentMoves = 0         -- Client: a number on every move, so an older one arriving late is ignored
local lastMove = {}         -- Host: the newest move number from each computer, peer -> number
local lastSnapshot = 0      -- Client: the newest snapshot number
local snapshots = 0         -- Host: snapshots sent
local spellCache = {}       -- Client: spells of the others' wind-ups, by their data


function PlayerSync.movementOnly(command)
    -- What a command holds for moving and facing, with nothing that acts on the world(casting, building, using)
    -- Unknown or broken fields from the network become nothing
    command = type(command) == "table" and command or PlayerInput.EMPTY
    return {
        left = command.left == true, right = command.right == true, jump = command.jump == true,
        aimUp = command.aimUp == true, aimDown = command.aimDown == true,
        aimX = type(command.aimX) == "number" and command.aimX or nil,
        aimY = type(command.aimY) == "number" and command.aimY or nil,
        keys = {},
    }
end


function PlayerSync.clean(command)
    -- A command from across the network made safe: true or false where the game expects them, numbers for the aim,
    -- quick-cast keys only by name
    local clean = PlayerSync.movementOnly(command)
    if type(command) ~= "table" then
        return clean
    end
    clean.cast, clean.use, clean.place = command.cast == true, command.use == true, command.place == true
    if type(command.keys) == "table" then
        for key, down in pairs(command.keys) do
            if type(key) == "string" and #key <= 16 then
                clean.keys[key] = down == true
            end
        end
    end
    return clean
end


function PlayerSync.trusted(fromX, fromY, toX, toY)
    -- A position a joined computer says its player is at, taken when it is near where the host has them: a computer
    -- runs a little ahead or behind, it cant be across the world(see TRUSTED_MOVE)
    local limit = TRUSTED_MOVE * TILE_SIZE
    return math.abs(toX - fromX) <= limit and math.abs(toY - fromY) <= limit
end


-- Client: its own command and where it is, every step
function PlayerSync.sendOwn(who, command)
    local x, y = who.body:getPosition()
    local vx, vy = who.body:getLinearVelocity()
    sentMoves = sentMoves + 1
    Net.toHost({type = "move", n = sentMoves, c = command or PlayerInput.EMPTY, x = x, y = y, vx = vx, vy = vy}, true)
end


-- Host: a joined computer's player acts on its command and is where that computer says
Net.on("move", function(message, peer)
    local who = WorldSync.playerOf(peer)
    if Net.role ~= "host" or who == nil or type(message.n) ~= "number" or message.n <= (lastMove[peer] or 0) then
        return
    end
    lastMove[peer] = message.n
    who.remoteCommand = PlayerSync.clean(message.c)
    local x, y, vx, vy = tonumber(message.x), tonumber(message.y), tonumber(message.vx), tonumber(message.vy)
    if x ~= nil and y ~= nil and vx ~= nil and vy ~= nil and not who:isDead() then
        local hx, hy = who.body:getPosition()
        if PlayerSync.trusted(hx, hy, x, y) then
            who.body:setPosition(x, y)
            who.body:setLinearVelocity(vx, vy)
        end
    end
end)


function PlayerSync.windupsOf(who)
    -- The circles a player is building, for the others to show: what input, how it aims, how far, how fast, the spell
    local list = {}
    for i, cast in ipairs(who.casts or {}) do
        if cast.phase == "building" then
            table.insert(list, {i = cast.input, a = cast.aim, k = cast.clock,
                v = who.combatStats and who.combatStats.castSpeed or 1, s = cast.spell:toData()})
        end
    end
    return list
end


function PlayerSync.applyWindups(who, list)
    -- Another player's circles as the host last said, they build on from there(see PlayerCasting.follow)
    local old = who.casts or {}
    who.casts = {}
    for i, w in ipairs(type(list) == "table" and list or {}) do
        local clock, speed = tonumber(w.k), tonumber(w.v)
        if type(w.s) == "table" and clock ~= nil and speed ~= nil and speed > 0 then
            local key = binser.serialize(w.i, w.s)
            local spell = spellCache[key]
            if spell == nil then
                local ok, made = pcall(Spell.fromData, w.s)
                spell = ok and made or nil
                spellCache[key] = spell
            end
            if spell ~= nil then
                local cast = nil
                for j, each in ipairs(old) do
                    if each.key == key then
                        cast = each     -- The same circle, its timeline kept
                    end
                end
                cast = cast or {key = key, input = w.i, spell = spell, aim = w.a == "keys" and "keys" or "mouse",
                    phase = "building",
                    timeline = MagicCircle.timeline(spell, PLAYER_CAST_RING_TIME / speed, PLAYER_CAST_RUNE_TIME / speed)}
                cast.clock = math.min(clock, cast.timeline.total)
                table.insert(who.casts, cast)
            end
        end
    end
end


-- Host: where every player is, a few times a second
function PlayerSync.hostStep(dt)
    sinceSnapshot = sinceSnapshot + dt
    if sinceSnapshot < 1 / SNAPSHOT_RATE then
        return
    end
    sinceSnapshot = 0
    snapshots = snapshots + 1
    local list = {}
    for i, each in ipairs(Players.all) do
        local x, y = each.body:getPosition()
        local vx, vy = each.body:getLinearVelocity()
        table.insert(list, {name = each.name, x = x, y = y, vx = vx, vy = vy, dead = each:isDead(),
            hp = each.hpBar.currentHP, maxHp = each.hpBar.maxHP, bed = each.sleeping,
            c = PlayerSync.movementOnly(each == Players.localPlayer and each.command or each.remoteCommand),
            w = PlayerSync.windupsOf(each)})
    end
    Net.broadcast({type = "players", n = snapshots, list = list}, true)
end


local function findPlayer(name)
    for i, each in ipairs(Players.all) do
        if each.name == name then
            return each
        end
    end
    return nil
end


-- Client: the other players are where the host says, and move on their own until the next snapshot
Net.on("players", function(message)
    if Net.role ~= "client" or game_state ~= IN_WORLD_STATE or type(message.list) ~= "table"
        or type(message.n) ~= "number" or message.n <= lastSnapshot then
        return
    end
    lastSnapshot = message.n
    local seen = {}
    for i, entry in ipairs(message.list) do
        local name = entry.name
        local x, y, vx, vy = tonumber(entry.x), tonumber(entry.y), tonumber(entry.vx), tonumber(entry.vy)
        if type(name) == "string" and name ~= Players.localPlayer.name and x and y and vx and vy then
            seen[name] = true
            local who = findPlayer(name)
            if who == nil then
                who = Players.add(Player:new(x, y, name), false)
            end
            who.body:setPosition(x, y)
            who.body:setLinearVelocity(vx, vy)
            who.remoteCommand = PlayerSync.movementOnly(entry.c)
            who.castsFromHost = true
            PlayerSync.applyWindups(who, entry.w)       -- The circles it is building
            who.sleeping = type(entry.bed) == "table" and tonumber(entry.bed.x) and tonumber(entry.bed.y) and entry.bed or nil
            -- How hurt it is(its bar over its head), and dead or not
            who.hpBar.maxHP = tonumber(entry.maxHp) or who.hpBar.maxHP
            who.hpBar.currentHP = tonumber(entry.hp) or who.hpBar.currentHP
            if entry.dead == true and not who:isDead() then
                who:die()
            elseif entry.dead ~= true and who:isDead() then
                who.deathTimer = nil
                who.body:setGravityScale(who:gravityScale())
            end
        end
    end
    -- Players the host no longer has left
    for i = #Players.all, 1, -1 do
        local who = Players.all[i]
        if who ~= Players.localPlayer and not seen[who.name] then
            Players.remove(who)
            who:destroy()
        end
    end
end)


-- A new connection starts its numbers again
Net.onStop(function()
    sentMoves, lastSnapshot, snapshots, sinceSnapshot, lastMove, spellCache = 0, 0, 0, 0, {}, {}
end)

Net.onLeave(function(peer)
    lastMove[peer] = nil
end)


function PlayerSync.drawNames()
    -- The other players' names over their heads, while connected
    if Net.role == "offline" then
        return
    end
    for i, each in ipairs(Players.all) do
        if each ~= Players.localPlayer and not each:isDead() then
            local x, y = each.body:getPosition()
            local text = each.name
            local w = PixelFont.width(text, 1)
            love.graphics.setColor(0, 0, 0, 0.5)
            love.graphics.rectangle("fill", x - w / 2 - 3, y - PLAYER_HEIGHT / 2 - 22, w + 6, PixelFont.height(1) + 4)
            love.graphics.setColor(1, 1, 1, 1)
            PixelFont.print(text, x, y - PLAYER_HEIGHT / 2 - 20, 1, "center")
        end
    end
end

return PlayerSync
