local Net = require "network.net"
local WorldSync = require "network.worldSync"
local Players = require "entities.players"
local Inventories = require "items.inventories"
local Equipments = require "items.equipments"
local Spellbooks = require "magic.spellbooks"
local Knowledge = require "magic.knowledge"
local binser = require "libraries.binser.binser"

-- A joined player's screens(see docs/multiplayer-network.md, milestone 3)
-- Every screen works on this computer's copy as it always did: the bag, gear, spellbook, known runes, stats and the
-- block that is open. A few times a second the joined computer looks for what its screens changed and sends the
-- result to the host, with what it changed it from. The host takes it only when its own copy is still what the joined
-- computer started from(nothing was picked up, nobody else used that chest, the furnace didnt finish meanwhile), and
-- answers with how things stand, which puts the joined computer back when it wasnt taken
-- So no screen knows about the network, and a new screen or a new kind of block works joined without changes
-- Crafting is the one asked for instead(it takes from every chest nearby, not one open block), and using a block that
-- opens no screen(an altar, a glyph wall, picking up a torch) is done by the host
local ScreenSync = {}

local SEND_RATE = 10        -- Times a second the joined computer looks for changes
local PENDING_WAIT = 3      -- Seconds it waits for an answer before it trusts the host's next word again

-- Fields of a block's data no screen changes: where it is, its health, and what it does on its own(a block class adds
-- its own in netVolatile, a furnace's progress)
local BLOCK_SKIP = {name = true, x = true, y = true, width = true, height = true, mx = true, my = true, dx = true,
    dy = true, hpBar = true}

-- Client
local since = 0
local seq = 0
local baseline = nil        -- The own state the host last agreed to
local pending = nil         -- {seq, own, at} sent and not answered yet
local watched = nil         -- {block, x, y, baseline}: the open block
-- Host
local watching = {}         -- peer -> {x, y, sent}: the block that player has open


local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for k, v in pairs(a) do
        if not same(v, b[k]) then
            return false
        end
    end
    for k in pairs(b) do
        if a[k] == nil then
            return false
        end
    end
    return true
end
ScreenSync.same = same


local function copyOf(value)
    -- A plain copy, the way it travels(so later changes to the player dont change it)
    return binser.deserialize(binser.serialize(value))[1]
end


function ScreenSync.ownOf(who)
    -- What a player's screens change, as plain data
    return copyOf({
        inventory = Inventories.toData(who.inventory), equipment = Equipments.toData(who.equipment),
        spellbook = Spellbooks.toData(who.spellbook), knowledge = who.knowledge,
        stats = who.stats, statPoints = who.statPoints,
    })
end


local function fill(old, new)
    -- old becomes new in place, so whatever holds old(an open screen) sees the change
    for k in pairs(old) do
        old[k] = nil
    end
    for k, v in pairs(new) do
        old[k] = v
    end
    setmetatable(old, getmetatable(new))
end


function ScreenSync.applyOwn(who, own)
    -- Puts plain own data on a player, false when it isnt whole
    if type(own) ~= "table" or type(own.inventory) ~= "table" or type(own.equipment) ~= "table"
        or type(own.spellbook) ~= "table" or type(own.stats) ~= "table" then
        return false
    end
    fill(who.inventory, Inventories.fromData(own.inventory))
    fill(who.equipment, (Equipments.fromData(own.equipment)))
    if not same(copyOf(Spellbooks.toData(who.spellbook)), own.spellbook) then
        -- Only when it changed: a spell stays the same circle otherwise(a circle doesnt react with itself, see magic/reactions)
        fill(who.spellbook, Spellbooks.fromData(own.spellbook))
    end
    fill(who.knowledge, Knowledge.fromData(own.knowledge))
    for stat, value in pairs(own.stats) do
        if who.stats[stat] ~= nil and type(value) == "number" then
            who.stats[stat] = value
        end
    end
    who.statPoints = math.max(0, math.floor(tonumber(own.statPoints) or who.statPoints))
    who.statsDirty = true
    return true
end


local function takeOwn(me, own)
    -- The host's word on this computer's player. Tracing guides a boss gave are told here, the host only shows its own
    -- player messages(see Boss:giveGuides). Not the ones it already had when it joined
    local before = Knowledge.guideCount(me.knowledge)
    if not ScreenSync.applyOwn(me, own) then
        return false
    end
    local new = Knowledge.guideCount(me.knowledge) - before
    if new > 0 and baseline ~= nil and uihandler ~= nil then
        uihandler:toast("You got " .. Knowledge.guideText(new) .. ", see the grimoire", BOSS_COLOR)
    end
    baseline = copyOf(own)
    return true
end


function ScreenSync.contentsOf(block)
    -- What a block's screen changes, as plain data: its whole data(an empty chest's too, a save keeps only its name)
    -- without where it is, its health and what it changes on its own
    local skip = block.netVolatile or {}
    local contents = {}
    for key, value in pairs(block.saveData ~= nil and block:saveData() or plainCopy(block)) do
        if not BLOCK_SKIP[key] and not skip[key] then
            contents[key] = value
        end
    end
    return copyOf(contents)
end


function ScreenSync.applyContents(block, contents)
    -- A block takes these contents, keeping what it does on its own
    -- Its whole data as a save keeps it, even when a save would keep only its name(see Map.blockEntry)
    local data = copyOf(block.saveData ~= nil and block:saveData() or plainCopy(block))
    for key, value in pairs(contents) do
        if not BLOCK_SKIP[key] and not (block.netVolatile or {})[key] then
            data[key] = value
        end
    end
    block:load(data)
end


local function blockAt(x, y)
    -- The block in a map cell, its big block's main part for a part of one
    local block = map:peek(x, y)
    if block ~= nil and block.owner ~= nil and type(block.owner) == "function" then
        block = block:owner() or block
    end
    return block
end


-- Client

local function openBlock()
    local screen = uihandler ~= nil and uihandler.characterScreen or nil
    return screen ~= nil and screen.block or nil
end


local function holding()
    -- A stack in the hand is in no bag, nothing is sent until it is put down
    local screen = uihandler ~= nil and uihandler.characterScreen or nil
    return screen ~= nil and screen.held ~= nil
end


function ScreenSync.busy()
    -- The joined computer has a change the host hasnt answered, or one not sent yet: the host's word waits
    if pending ~= nil then
        return true
    end
    local me = Players.localPlayer
    return baseline ~= nil and me ~= nil and not same(ScreenSync.ownOf(me), baseline)
end


function ScreenSync.agree(own)
    -- The host's word on this player's own state, when nothing of ours is waiting(see StateSync)
    local me = Players.localPlayer
    if me == nil or pending ~= nil then
        return
    end
    if baseline ~= nil and not same(ScreenSync.ownOf(me), baseline) then
        return      -- A change made here goes first, the host answers it
    end
    takeOwn(me, own)
end


local function watch()
    -- The open block changed: the host is told, it sends that block's contents while it stays open
    local block = openBlock()
    local current = watched and watched.block or nil
    if block == current then
        return
    end
    if block == nil then
        watched = nil
        Net.toHost({type = "watch"})
        return
    end
    watched = {block = block, x = block.mx, y = block.my, baseline = ScreenSync.contentsOf(block)}
    Net.toHost({type = "watch", x = block.mx, y = block.my})
end


function ScreenSync.clientStep(dt)
    local me = Players.localPlayer
    if me == nil then
        return
    end
    watch()
    since = since + dt
    if pending ~= nil and love.timer.getTime() - pending.at > PENDING_WAIT then
        pending = nil       -- No answer, the host's next word is taken
    end
    if since < 1 / SEND_RATE or pending ~= nil or holding() then
        return
    end
    since = 0
    local own = ScreenSync.ownOf(me)
    baseline = baseline or own
    local ownChanged = not same(own, baseline)
    local contents = watched and ScreenSync.contentsOf(watched.block) or nil
    local blockChanged = watched ~= nil and not same(contents, watched.baseline)
    if not ownChanged and not blockChanged then
        return
    end
    seq = seq + 1
    local message = {type = "mine", seq = seq, base = baseline, own = own}
    if blockChanged then
        message.block = {x = watched.x, y = watched.y, base = watched.baseline, contents = contents}
    end
    pending = {seq = seq, own = own, contents = blockChanged and contents or nil, at = love.timer.getTime()}
    Net.toHost(message)
end


Net.on("mined", function(message)
    -- The host's answer: taken or not, how things stand now
    local me = Players.localPlayer
    if Net.role ~= "client" or me == nil or pending == nil or message.seq ~= pending.seq then
        return
    end
    local sent, sentContents = pending.own, pending.contents
    pending = nil
    if watched ~= nil and sentContents ~= nil then
        -- The open block: the host has what was sent, or it sends how the block is now right after this answer
        if message.taken then
            watched.baseline = sentContents
        else
            watched.stale = true
        end
    end
    if message.taken and not same(ScreenSync.ownOf(me), sent) then
        baseline = sent     -- Changed again while it was on its way: the newer change goes next, from what the host has
    elseif type(message.own) == "table" then
        takeOwn(me, message.own)
    end
    if not message.taken and uihandler ~= nil then
        uihandler:toast("That changed meanwhile, try again")
    end
end)


Net.on("contents", function(message)
    -- The open block as it is on the host(a furnace working, another player taking from the chest)
    if Net.role ~= "client" or watched == nil or message.x ~= watched.x or message.y ~= watched.y
        or type(message.contents) ~= "table" then
        return
    end
    if not watched.stale and (pending ~= nil or holding()
        or not same(ScreenSync.contentsOf(watched.block), watched.baseline)) then
        return      -- A change of ours goes first, the host answers it
    end
    ScreenSync.applyContents(watched.block, message.contents)
    watched.baseline = ScreenSync.contentsOf(watched.block)
    watched.stale = nil
end)


function ScreenSync.craft(recipe, times)
    -- Crafting from a joined computer is asked of the host, the made items come back with the bag(see StateSync)
    Net.toHost({type = "craft", recipe = require("items.crafting").keyOf(recipe), times = times})
end


function ScreenSync.interact(x, y, pick)
    -- Using a block that opens no screen is the host's to do, for the player there
    Net.toHost({type = "interact", x = x, y = y, pick = pick == true})
end


-- Host

local function sendContents(peer, look)
    local block = blockAt(look.x, look.y)
    if block == nil then
        return
    end
    local contents = ScreenSync.contentsOf(block)
    if look.sent == nil or not same(contents, look.sent) then
        look.sent = contents
        Net.send(peer, {type = "contents", x = look.x, y = look.y, contents = contents})
    end
end


local function near(who, x, y)
    -- A joined player only changes blocks within its reach(a little more, the block can be big), their Mana Controller from
    -- anywhere: they walk to the spots they pick for its cores(see CharacterScreen:blockInReach)
    local block = blockAt(x, y)
    if block ~= nil and block.runsAnywhere and block.mayUse ~= nil and block:mayUse(who) then
        return true
    end
    local px, py = who:mapCenter()
    return distance(px, py + 1, x, y) < INTERACT_DISTANCE + 3
end


Net.on("watch", function(message, peer)
    if Net.role ~= "host" or WorldSync.remotes()[peer] == nil then
        return
    end
    local x, y = tonumber(message.x), tonumber(message.y)
    watching[peer] = x and y and {x = x, y = y} or nil
end)


function ScreenSync.take(who, message)
    -- A joined player's change, taken when the host's copy is still what it was made from. Returns whether it was
    local block = nil

    if type(message.block) == "table" then
        local x, y = tonumber(message.block.x), tonumber(message.block.y)
        block = x and y and blockAt(x, y) or nil
        if block == nil or not near(who, x, y) or type(message.block.contents) ~= "table"
            or not same(ScreenSync.contentsOf(block), message.block.base) then
            return false
        end
    end
    if not same(ScreenSync.ownOf(who), message.base) then
        return false
    end
    if not ScreenSync.applyOwn(who, message.own) then
        return false
    end
    if block ~= nil then
        ScreenSync.applyContents(block, message.block.contents)
    end
    return true
end


Net.on("mine", function(message, peer)
    local who = WorldSync.remotes()[peer]
    if Net.role ~= "host" or who == nil or type(message.seq) ~= "number" then
        return
    end
    local taken = ScreenSync.take(who, message)
    Net.send(peer, {type = "mined", seq = message.seq, taken = taken, own = ScreenSync.ownOf(who)})
    local look = watching[peer]
    if look ~= nil then
        look.sent = nil     -- Its block is sent again as it is now, after this change or instead of it
        sendContents(peer, look)
    end
end)


Net.on("craft", function(message, peer)
    local who = WorldSync.remotes()[peer]
    local recipe = require("items.crafting").byKey(message.recipe)
    if Net.role ~= "host" or who == nil or recipe == nil then
        return
    end
    local times = math.max(1, math.min(999, math.floor(tonumber(message.times) or 1)))
    require("items.crafting").craft(who, recipe, times)
end)


Net.on("interact", function(message, peer)
    local who = WorldSync.remotes()[peer]
    local x, y = tonumber(message.x), tonumber(message.y)
    if Net.role ~= "host" or who == nil or x == nil or y == nil or who:isDead() then
        return
    end
    who:interactAt(x, y, message.pick == true)
end)


function ScreenSync.hostStep()
    -- Each open block as it is now, to the player who has it open, when it changed
    for peer, look in pairs(watching) do
        if WorldSync.remotes()[peer] == nil then
            watching[peer] = nil
        else
            sendContents(peer, look)
        end
    end
end


function ScreenSync.reset()
    since, seq, baseline, pending, watched = 0, 0, nil, nil, nil
    watching = {}
end

Net.onLeave(function(peer) watching[peer] = nil end)
Net.onStop(function() ScreenSync.reset() end)
Net.on("welcome", function() ScreenSync.reset() end)

-- A joined computer's crafting and block use go to the host(see Crafting.askHost, Player.askHost)
require("items.crafting").askHost = function(recipe, times)
    if Net.role ~= "client" then
        return false
    end
    ScreenSync.craft(recipe, times)
    return true
end
require("entities.player").askHost = function(x, y, pick)
    if Net.role ~= "client" then
        return false
    end
    ScreenSync.interact(x, y, pick)
    return true
end

return ScreenSync
