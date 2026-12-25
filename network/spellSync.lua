local Net = require "network.net"
local WorldSync = require "network.worldSync"
local EntitySync = require "network.entitySync"
local Players = require "entities.players"
local Popups = require "world_utils.popups"
local ElementFx = require "magic.elementFx"
local SpellLook = require "magic.spellLook"
local Reactions = require "magic.reactions"
local Spell = require "magic.spell"
local Spells = require "magic.spells"
local binser = require "libraries.binser.binser"
local Sound = require "world_utils.sound"

-- Spells, cast circles and popups on every computer(see docs/multiplayer-network.md, step 6)
-- Only the host runs spells: they hit, dig, burn and cast their children there. A few times a second it tells each
-- joined computer about the spells near its player, what each looks like(Form:netState), and the joined computer
-- draws a ghost of each with that form's own draw. A ghost has the form's look but none of its body: it never runs
-- the form's update, so it can't hit or change anything. Its circle and the caster raising its hands come as an event
-- when the spell is cast, and so do the words over the world(Popups, a shield's "Blocked")
local SpellSync = {}

local nextId = 0
local sinceSnapshot = 0
local snapshots = 0
local lastSnapshot = 0
local castQueue = {}        -- Host: circles shown this step
local popupQueue = {}       -- Host: popups shown this step
local boltQueue = {}        -- Host: lightning bolts of this step
local cloudQueue = {}       -- Host: steam of this step(see magic/reactions)
local impactQueue = {}      -- Host: hits of this step, only their look
local soundQueue = {}       -- Host: sounds of this step(see world_utils/sound)
local MAX_SOUNDS = 16       -- Most of them sent in a step
local MAX_IMPACTS = 24      -- Most of them sent in a step, more than that is a blur anyway
local spellIds = setmetatable({}, {__mode = "k"})     -- Host: spell -> {id, data, version} so data goes once
local sentSpells = {}       -- Host: peer -> {["id:version"] = true}
local knownSpells = {}      -- Client: id -> {version, spell}
local formNames = nil       -- Form class -> its rune's name(the name the other computer finds it by)


local function numbered(thing)
    if thing.netId == nil then
        nextId = nextId + 1
        thing.netId = nextId
    end
    return thing.netId
end


local function near(x, y, viewer)
    local px, py = viewer.body:getWorldCenter()
    local range = NET_VIEW_DISTANCE * TILE_SIZE
    return math.abs(x - px) <= range and math.abs(y - py) <= range
end


local function formName(instance)
    -- The name of the rune whose form this instance is
    if formNames == nil then
        formNames = {}
        for name, rune in pairs(RUNE_REGISTRY) do
            if rune.form ~= nil then
                formNames[rune.form] = name
            end
        end
    end
    return formNames[getmetatable(instance)]
end


-- Ghosts: a ghost is the form's own class under a few changes, so the form draws and lights itself as it does on the
-- host from the fields it was sent. Its body is a stand-in that only says where it is
local GhostBody = {}
GhostBody.__index = GhostBody
function GhostBody:getWorldCenter() return self.ghost.x, self.ghost.y end
function GhostBody:getPosition() return self.ghost.x, self.ghost.y end
function GhostBody:getLinearVelocity() return self.ghost.vx or 0, self.ghost.vy or 0 end
function GhostBody:isDestroyed() return false end

local ghostClasses = {}     -- Form class -> its ghost class

local function ghostClass(form)
    local class = ghostClasses[form]
    if class == nil then
        class = setmetatable({}, {__index = form})
        class.__index = class
        function class:getPosition() return self.x, self.y end
        function class:targetGone() return false end
        function class:isFixture() return false end
        function class:update() end
        function class:ghostUpdate(dt)
            -- Between snapshots it keeps going the way it went, and its clock runs(an Area grows on it)
            self.x, self.y = self.x + (self.vx or 0) * dt, self.y + (self.vy or 0) * dt
            if type(self.time) == "number" then
                self.time = self.time + dt
            end
        end
        ghostClasses[form] = class
    end
    return class
end


function SpellSync.makeGhost(name, state)
    -- A ghost of the form of the rune called name, looking like state, nil for an unknown form
    local rune = type(name) == "string" and RUNE_REGISTRY[name] or nil
    if rune == nil or rune.form == nil or type(state) ~= "table" or type(state.x) ~= "number"
        or type(state.y) ~= "number" then
        return nil
    end
    local ghost = setmetatable(state, ghostClass(rune.form))
    ghost.body = setmetatable({ghost = ghost}, GhostBody)
    ghost.color = type(ghost.color) == "table" and ghost.color or {1, 1, 1}
    return ghost
end


-- Host
function SpellSync.snapshotFor(viewer)
    local list = {}
    for i, entry in ipairs(spells.spells) do
        local instance = entry.instance
        local name = formName(instance)
        local x, y = instance:getPosition()
        if name ~= nil and x ~= nil and near(x, y, viewer) then
            local state = instance:netState()
            if instance.body ~= nil and not instance.body:isDestroyed() then
                state.vx, state.vy = instance.body:getLinearVelocity()
            end
            table.insert(list, {id = numbered(instance), form = name, state = state})
        end
    end
    return list
end


local function spellEntry(spell)
    -- The spell's id and its data, a new version when it was changed since it was last sent
    local data = binser.serialize(spell:toData())
    local known = spellIds[spell]
    if known == nil then
        nextId = nextId + 1
        known = {id = nextId, data = data, version = 1}
        spellIds[spell] = known
    elseif known.data ~= data then
        known.data, known.version = data, known.version + 1
    end
    return known
end


local function onCircle(spell, x, y, dirX, dirY, built, caster)
    if Net.role ~= "host" then
        return
    end
    local who = nil
    if caster ~= nil then
        who = Players.isPlayer(caster) and {player = caster.name} or (caster.netId and {enemy = caster.netId}) or nil
    end
    table.insert(castQueue, {spell = spell, x = x, y = y, dirX = dirX, dirY = dirY, built = built == true, who = who})
end


local function onPopup(text, x, y, color)
    if Net.role == "host" then
        table.insert(popupQueue, {text = text, x = x, y = y, color = color})
    end
end


local function onBolt(x1, y1, x2, y2, strike)
    if Net.role == "host" then
        table.insert(boltQueue, {x1, y1, x2, y2, strike == true})
    end
end


local function onImpact(elements, color, x, y, size)
    if Net.role == "host" and #impactQueue < MAX_IMPACTS then
        table.insert(impactQueue, {e = elements, c = {color[1], color[2], color[3]}, x = math.floor(x), y = math.floor(y), s = size})
    end
end


local function onSound(name, x, y, options, who)
    -- who is set for a sound only that player hears. The same sound twice in a step at one place is one
    if Net.role ~= "host" or #soundQueue >= MAX_SOUNDS then
        return
    end
    for i, each in ipairs(soundQueue) do
        if each.n == name and each.who == who and (who ~= nil or distance(each.x, each.y, x, y) < 4 * TILE_SIZE) then
            return
        end
    end
    options = options or {}
    table.insert(soundQueue, {n = name, x = x, y = y, v = options.volume, p = options.pitch, r = options.reach, who = who})
end


local function onCloud(x, y, r)
    if Net.role == "host" then
        table.insert(cloudQueue, {x, y, r})
    end
end


function SpellSync.hostStep(dt)
    -- The circles and popups of this step to whoever is near them, and a snapshot of the spells now and then
    local remotes = WorldSync.remotes()
    if #castQueue > 0 or #popupQueue > 0 or #boltQueue > 0 or #cloudQueue > 0 or #impactQueue > 0 or #soundQueue > 0 then
        for peer, viewer in pairs(remotes) do
            local sent = sentSpells[peer] or {}
            sentSpells[peer] = sent
            local casts, popups, bolts, clouds, impacts = {}, {}, {}, {}, {}
            for i, cast in ipairs(castQueue) do
                if near(cast.x, cast.y, viewer) then
                    local entry = spellEntry(cast.spell)
                    local key = entry.id .. ":" .. entry.version
                    table.insert(casts, {id = entry.id, version = entry.version, data = not sent[key] and entry.data or nil,
                        x = cast.x, y = cast.y, dirX = cast.dirX, dirY = cast.dirY, built = cast.built, who = cast.who,
                        sound = cast.spell.castSound})
                    sent[key] = true
                end
            end
            for i, popup in ipairs(popupQueue) do
                if near(popup.x, popup.y, viewer) then
                    table.insert(popups, popup)
                end
            end
            for i, bolt in ipairs(boltQueue) do
                if near(bolt[3], bolt[4], viewer) then
                    table.insert(bolts, bolt)
                end
            end
            for i, cloud in ipairs(cloudQueue) do
                if near(cloud[1], cloud[2], viewer) then
                    table.insert(clouds, cloud)
                end
            end
            for i, impact in ipairs(impactQueue) do
                if near(impact.x, impact.y, viewer) then
                    table.insert(impacts, impact)
                end
            end
            local sounds = {}
            for i, sound in ipairs(soundQueue) do
                if sound.who == viewer then
                    table.insert(sounds, {n = sound.n})
                elseif sound.who == nil and near(sound.x, sound.y, viewer) then
                    table.insert(sounds, {n = sound.n, x = math.floor(sound.x), y = math.floor(sound.y), v = sound.v, p = sound.p, r = sound.r})
                end
            end
            if #sounds > 0 then
                Net.send(peer, {type = "sounds", list = sounds}, true)      -- A lost one is no harm
            end
            if #impacts > 0 then
                Net.send(peer, {type = "impacts", list = impacts}, true)     -- Only a look, a lost one is no harm
            end
            if #casts > 0 or #popups > 0 or #bolts > 0 or #clouds > 0 then
                Net.send(peer, {type = "casts", casts = casts, popups = popups, bolts = bolts, clouds = clouds})      -- Reliable, an event
            end
        end
        castQueue, popupQueue, boltQueue, cloudQueue, impactQueue, soundQueue = {}, {}, {}, {}, {}, {}
    end

    sinceSnapshot = sinceSnapshot + dt
    if sinceSnapshot < 1 / SNAPSHOT_RATE then
        return
    end
    sinceSnapshot = 0
    snapshots = snapshots + 1
    for peer, viewer in pairs(remotes) do
        Net.send(peer, {type = "spells", n = snapshots, list = SpellSync.snapshotFor(viewer)}, true)    -- A snapshot
    end
end


-- Client
function SpellSync.applySnapshot(message)
    if type(message.n) ~= "number" or message.n <= lastSnapshot or type(message.list) ~= "table" then
        return
    end
    lastSnapshot = message.n
    local ghosts = {}
    for i, entry in ipairs(message.list) do
        if type(entry.id) == "number" then
            ghosts[entry.id] = SpellSync.makeGhost(entry.form, entry.state)
        end
    end
    spells.ghosts = ghosts
end


local function casterOf(who)
    if type(who) ~= "table" then
        return nil
    end
    if who.player ~= nil then
        for i, each in ipairs(Players.all) do
            if each.name == who.player and each ~= Players.localPlayer then
                return each
            end
        end
    elseif who.enemy ~= nil then
        return EntitySync.copyOf(who.enemy)
    end
end


function SpellSync.applyCasts(message)
    for i, cast in ipairs(type(message.casts) == "table" and message.casts or {}) do
        local x, y, dirX, dirY = tonumber(cast.x), tonumber(cast.y), tonumber(cast.dirX), tonumber(cast.dirY)
        if type(cast.id) == "number" and x and y and dirX and dirY then
            local known = knownSpells[cast.id]
            if type(cast.data) == "string" and (known == nil or known.version ~= cast.version) then
                local ok, data = pcall(binser.deserialize, cast.data)
                if ok and type(data) == "table" and type(data[1]) == "table" then
                    known = {version = cast.version, spell = Spell.fromData(data[1])}
                    knownSpells[cast.id] = known
                end
            end
            if known ~= nil then
                -- Not in the spell's data. Only a plain name, it becomes a file path
                known.spell.castSound = type(cast.sound) == "string" and cast.sound:match("^%w+$") or nil
                spells:addCircle(known.spell, x, y, dirX, dirY, cast.built == true)
            end
            local caster = casterOf(cast.who)
            if caster ~= nil and caster.castAt ~= nil then
                caster:castAt(dirX, dirY)
            end
        end
    end
    for i, popup in ipairs(type(message.popups) == "table" and message.popups or {}) do
        if type(popup.text) == "string" and tonumber(popup.x) and tonumber(popup.y) then
            Popups.add(popup.text, popup.x, popup.y, type(popup.color) == "table" and popup.color or nil)
        end
    end
    for i, bolt in ipairs(type(message.bolts) == "table" and message.bolts or {}) do
        local x1, y1, x2, y2 = tonumber(bolt[1]), tonumber(bolt[2]), tonumber(bolt[3]), tonumber(bolt[4])
        if x1 and y1 and x2 and y2 then
            ElementFx.bolt(x1, y1, x2, y2, bolt[5] == true)
        end
    end
    for i, cloud in ipairs(type(message.clouds) == "table" and message.clouds or {}) do
        local x, y, r = tonumber(cloud[1]), tonumber(cloud[2]), tonumber(cloud[3])
        if x and y and r then
            Reactions.cloud(x, y, math.min(r, 10 * TILE_SIZE))
        end
    end
end


function SpellSync.applyImpacts(message)
    for i, impact in ipairs(type(message.list) == "table" and message.list or {}) do
        local x, y, size = tonumber(impact.x), tonumber(impact.y), tonumber(impact.s)
        local c = type(impact.c) == "table" and impact.c or {}
        if x and y and size and tonumber(c[1]) and tonumber(c[2]) and tonumber(c[3]) then
            SpellLook.impact(type(impact.e) == "table" and impact.e or nil, c, x, y, math.min(size, 200))
        end
    end
end


function SpellSync.applySounds(message)
    for i, sound in ipairs(type(message.list) == "table" and message.list or {}) do
        -- Only a plain name, it becomes a file path
        if type(sound.n) == "string" and sound.n:match("^%w+$") then
            local x, y = tonumber(sound.x), tonumber(sound.y)
            if x and y then
                Sound.near(sound.n, x, y, {volume = tonumber(sound.v), pitch = tonumber(sound.p), reach = tonumber(sound.r)})
            else
                Sound.ui(sound.n)
            end
        end
    end
end


Net.on("sounds", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        SpellSync.applySounds(message)
    end
end)

Net.on("impacts", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        SpellSync.applyImpacts(message)
    end
end)

Net.on("spells", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        SpellSync.applySnapshot(message)
    end
end)

Net.on("casts", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        SpellSync.applyCasts(message)
    end
end)


function SpellSync.reset()
    sinceSnapshot, snapshots, lastSnapshot = 0, 0, 0
    castQueue, popupQueue, boltQueue, cloudQueue, impactQueue, soundQueue, sentSpells, knownSpells = {}, {}, {}, {}, {}, {}, {}, {}
end

-- Every world's spells tell this about their circles, the popups about their words
Spells.onCircle = onCircle
Popups.onAdd = onPopup
ElementFx.onBolt = onBolt
SpellLook.onImpact = onImpact
Sound.onPlay = onSound
Reactions.onCloud = onCloud

Net.onStop(function() SpellSync.reset() end)
Net.on("welcome", function() SpellSync.reset() end)
-- A peer that left takes what it was sent with it
Net.onLeave(function(peer) sentSpells[peer] = nil end)

return SpellSync
