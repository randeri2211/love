local Net = require "network.net"
local WorldSync = require "network.worldSync"
local Players = require "entities.players"
local Inventories = require "items.inventories"
local Equipments = require "items.equipments"
local binser = require "libraries.binser.binser"
local Entity = require "entities.entity"
local ScreenSync = require "network.screenSync"
local Meals = require "items.meals"
local Potions = require "items.potions"
local DeathRules = require "world_utils.deathRules"
local Sleep = require "world_utils.sleep"

-- Each joined player's own state, and every player's look(see docs/multiplayer-network.md, step 7)
-- The host's copy of a joined player is the one that is hurt, gains XP, picks things up and dies. A few times a second
-- the host tells that player's computer how it stands(health, mana, level, XP, stats, dead or not), and when they
-- changed, its bag and gear. It also tells everyone what each player wears and holds, so their copies are drawn with it
-- (a player draws whatever is in its equipment, see Player:updateAnimation)
local StateSync = {}

local sinceVitals = 0
local sinceItems = 0
local lastVitals = {}       -- Host: player -> the vitals it was last sent
local lastItems = {}        -- Host: player -> its bag and gear as last sent
local lastLooks = {}        -- Host: player -> what it wore when everyone was last told
local looks = {}            -- Client: player name -> what it wears, put on its copy when there is one
local VITALS_RATE = 10      -- Times a second
local ITEMS_RATE = 4


function StateSync.vitalsOf(who)
    local returnAt = false      -- Where it comes back, while it is dead(see Player:returnPoint)
    if who:isDead() then
        local x, y = who:returnPoint()
        returnAt = {x = x, y = y}
    end
    return {
        hp = who.hpBar.currentHP, mana = who.manaBar.currentMana, level = who.level, xp = who.xp,
        statPoints = who.statPoints, stats = who.stats, dead = who:isDead(), deathTimer = who.deathTimer,
        meal = who.meal or false, potion = who.potion or false,
        weakness = who.weakness or false, lost = who.lost == true, bed = who.bed or false, returnAt = returnAt,
        sleeping = who.sleeping or false,
    }
end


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


local function forwardPush(who, vx, vy)
    -- Host: a joined player was pushed(knockback, recoil), its own computer moves it, so it is pushed there too
    for peer, each in pairs(WorldSync.remotes()) do
        if each == who then
            Net.send(peer, {type = "push", vx = vx, vy = vy})
        end
    end
end


function StateSync.hostStep(dt)
    sinceVitals = sinceVitals + dt
    sinceItems = sinceItems + dt
    if sinceVitals >= 1 / VITALS_RATE then
        sinceVitals = 0
        for peer, who in pairs(WorldSync.remotes()) do
            who.onPush = forwardPush
            local vitals = StateSync.vitalsOf(who)
            if not same(vitals, lastVitals[who]) then
                lastVitals[who] = vitals
                Net.send(peer, {type = "me", vitals = vitals})
            end
        end
    end
    if sinceItems >= 1 / ITEMS_RATE then
        sinceItems = 0
        for peer, who in pairs(WorldSync.remotes()) do
            -- Everything its screens change(see network/screenSync)
            local own = ScreenSync.ownOf(who)
            if not ScreenSync.same(own, lastItems[who]) then
                lastItems[who] = own
                Net.send(peer, {type = "items", own = own})
            end
        end
        -- Everyone's look, the host's own player too, when it changed
        for i, who in ipairs(Players.all) do
            local look = binser.serialize(Equipments.toData(who.equipment))
            if look ~= lastLooks[who] then
                lastLooks[who] = look
                Net.broadcast({type = "look", name = who.name, look = look})
            end
        end
    end
end


-- Client
function StateSync.applyVitals(me, vitals)
    if type(vitals) ~= "table" then
        return
    end
    local level = tonumber(vitals.level)
    if level ~= nil and level > (me.level or level) and uihandler ~= nil then
        uihandler:toast(string.format("Level %d, %d stat points to spend", level, tonumber(vitals.statPoints) or 0),
            LEVEL_COLOR)
    end
    me.level = level or me.level
    me.xp = tonumber(vitals.xp) or me.xp
    -- Stats and their points come with the bag, the character screen spends them(see network/screenSync)
    local weakness = DeathRules.clean(vitals.weakness)
    if (weakness and weakness.ends) ~= (me.weakness and me.weakness.ends) then
        me.weakness, me.statsDirty = weakness, true
    end
    me.lost = vitals.lost == true
    me:setBed(type(vitals.bed) == "table" and vitals.bed or nil)
    -- Only when it changed: one that just got up here is still asleep in what the host sent before it heard
    local sleeping = type(vitals.sleeping) == "table" and tonumber(vitals.sleeping.x) and tonumber(vitals.sleeping.y) and vitals.sleeping or nil
    if (sleeping ~= nil) ~= (me.toldSleeping == true) then
        me.toldSleeping = sleeping ~= nil
        if sleeping ~= nil then
            Sleep.lieDown(me, sleeping)
        else
            Sleep.wake(me)
        end
    end
    if type(vitals.returnAt) == "table" and tonumber(vitals.returnAt.x) and tonumber(vitals.returnAt.y) then
        me.returnAt = {x = tonumber(vitals.returnAt.x), y = tonumber(vitals.returnAt.y)}
    end
    if vitals.dead == true and not me:isDead() then
        me:die()
        me.deathTimer = tonumber(vitals.deathTimer) or me.deathTimer
    elseif vitals.dead ~= true and me:isDead() then
        me:respawn()
    end
    me.hpBar.currentHP = tonumber(vitals.hp) or me.hpBar.currentHP
    local meal = Meals.clean(vitals.meal)
    if (meal and meal.from) ~= (me.meal and me.meal.from) then
        me.meal, me.statsDirty = meal, true
    end
    local potion = Potions.clean(vitals.potion)
    if (potion and potion.ready) ~= (me.potion and me.potion.ready) then
        me.potion, me.statsDirty = potion, true
    end
    me.manaBar.currentMana = tonumber(vitals.mana) or me.manaBar.currentMana
end




function StateSync.applyLook(who, look)
    local ok, data = pcall(binser.deserialize, look)
    if ok and type(data) == "table" and type(data[1]) == "table" then
        who.equipment = (Equipments.fromData(data[1]))
        who.statsDirty = true
    end
end


local function inWorld()
    return Net.role == "client" and game_state == IN_WORLD_STATE and Players.localPlayer ~= nil
end

Net.on("me", function(message)
    if inWorld() then
        StateSync.applyVitals(Players.localPlayer, message.vitals)
    end
end)

Net.on("items", function(message)
    -- Taken unless a change of this computer's screens is on its way(see ScreenSync.agree)
    if inWorld() and type(message.own) == "table" then
        ScreenSync.agree(message.own)
    end
end)

Net.on("push", function(message)
    local vx, vy = tonumber(message.vx), tonumber(message.vy)
    if inWorld() and vx and vy then
        Entity.push(Players.localPlayer, vx, vy)
    end
end)

Net.on("look", function(message)
    if inWorld() and type(message.name) == "string" and type(message.look) == "string" then
        looks[message.name] = message.look
    end
end)


function StateSync.clientStep()
    -- Each other player wears what it was last said to(a look can come before its copy does)
    for i, each in ipairs(Players.all) do
        local look = looks[each.name]
        if look ~= nil and each ~= Players.localPlayer and each.netLook ~= look then
            each.netLook = look
            StateSync.applyLook(each, look)
        end
    end
end


function StateSync.reset()
    sinceVitals, sinceItems, lastVitals, lastItems, lastLooks, looks = 0, 0, {}, {}, {}, {}
end

-- Someone new joined: everyone's look goes to them too(they have none of it yet)
Net.onJoin(function()
    lastLooks = {}
end)
Net.onStop(function() StateSync.reset() end)
Net.on("welcome", function() looks = {} end)

return StateSync
