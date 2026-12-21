-- Gear events: what worn gear does when something happens, the "on" part of an effect(see items/sets for the rest)
--   on = {hit = {entry...}, kill = {entry...}, hurt = {entry...}}
--   hit: a spell of the wearer hit a creature(see Form:hit), ctx.damage is the hit before armor, ctx.target what it hit
--   kill: an enemy died(see Entity:damage, the same deaths that give the killer XP), ctx.target the one that died
--   hurt: the wearer took damage(see Player:damage), ctx.damage what it lost, ctx.source who did it when known
-- An entry is {chance = 1, cooldown = seconds(none by default), and what it does}:
--   heal = HP back, mana = mana back, leech = part of ctx.damage as HP back,
--   thorns = part of ctx.damage dealt back to ctx.source(plain damage, hurt only)
-- Say what it does in the effect's text like any other effect
local Players = require "entities.players"
local GearEvents = {}

GearEvents.EVENTS = {"hit", "kill", "hurt"}


function GearEvents.empty()
    local events = {}
    for i, name in ipairs(GearEvents.EVENTS) do
        events[name] = {}
    end
    return events
end


function GearEvents.collect(events, effect)
    -- Adds the entries of an effect's on table to events(by event name)
    for name, entries in pairs(effect.on or {}) do
        for i, entry in ipairs(entries) do
            table.insert(events[name], entry)
        end
    end
end


local function ready(entity, entry)
    -- An entry with a cooldown waits that long after it last went off, per wearer
    if (entry.cooldown or 0) <= 0 then
        return true
    end
    entity.gearCooldowns = entity.gearCooldowns or setmetatable({}, {__mode = "k"})
    local now = love.timer.getTime()
    if now < (entity.gearCooldowns[entry] or 0) then
        return false
    end
    entity.gearCooldowns[entry] = now + entry.cooldown
    return true
end


function GearEvents.fire(entity, name, ctx)
    -- Runs every entry the entity's gear has for this event
    local events = entity ~= nil and entity.combatStats and entity.combatStats.gearEvents
    local entries = events and events[name]
    if entries == nil or #entries == 0 or entity.dying or (entity.isDead and entity:isDead()) then
        return
    end
    ctx = ctx or {}
    for i, entry in ipairs(entries) do
        if love.math.random() < (entry.chance or 1) and ready(entity, entry) then
            local heal = (entry.heal or 0) + (entry.leech or 0) * (ctx.damage or 0)
            if heal > 0 and entity.hpBar ~= nil then
                entity.hpBar.currentHP = math.min(entity.hpBar.maxHP, entity.hpBar.currentHP + heal)
            end
            if (entry.mana or 0) > 0 and entity.manaBar ~= nil then
                entity.manaBar.currentMana = math.min(entity.manaBar.maxMana, entity.manaBar.currentMana + entry.mana)
            end
            local source = ctx.source
            if (entry.thorns or 0) > 0 and source ~= nil and source ~= entity and source.damage ~= nil and not source.dying
                    and (ctx.damage or 0) > 0 then
                if Players.isPlayer(entity) then
                    source.lastHitBy = entity     -- Thorns that kill count for the wearer(see Entity:killer)
                end
                source:damage(ctx.damage * entry.thorns)
            end
        end
    end
end

return GearEvents
