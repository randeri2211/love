-- Every player in the world(see docs/multiplayer-step1.md)
-- There is no one global player: game logic asks this list for the player it needs
-- (the nearest, every living one), view code(the UI, camera, HUD) uses the local one
-- The local player is made in initVars(see system_utils), reading the old global player is an error(see main.lua)

local Players = {}

Players.all = {}            -- Every player in the world, in the order they joined
Players.localPlayer = nil   -- The one this computer controls and shows


function Players.reset()
    -- A new or loaded world starts with no players
    Players.all = {}
    Players.localPlayer = nil
end


function Players.add(player, isLocal)
    -- The first player added is the local one unless one is named, isLocal false says it never is(a joined player,
    -- on a dedicated server that has no local player of its own)
    table.insert(Players.all, player)
    if isLocal or (isLocal == nil and Players.localPlayer == nil) then
        Players.localPlayer = player
    end
    return player
end


function Players.remove(player)
    for i, other in ipairs(Players.all) do
        if other == player then
            table.remove(Players.all, i)
            break
        end
    end
    if Players.localPlayer == player then
        Players.localPlayer = Players.all[1]
    end
    -- The blocks around it lose their hitboxes unless another area has them(see manageHitbox)
    if map ~= nil and map.releaseHitboxes ~= nil then
        map:releaseHitboxes(player)
    end
end


function Players.isPlayer(entity)
    for i, player in ipairs(Players.all) do
        if player == entity then
            return true
        end
    end
    return false
end


function Players.friendlyFire()
    -- True when the world lets players hurt each other(a world setting, off unless chosen when it was made)
    return map ~= nil and map.settings ~= nil and map.settings.friendlyFire == true
end


function Players.spares(caster, entity)
    -- True when a hit from caster passes entity by because they are on the same side: a player's spells never hurt
    -- another player unless the world has friendly fire, and a bound automaton's(alliedWithPlayer) never hurt any player
    -- Bound automatons are on the players' side whatever the world allows(see entities/automaton)
    if caster == nil or entity == nil then
        return false
    end
    if entity.automaton then
        return caster.alliedWithPlayer == true or Players.isPlayer(caster)
    end
    if not Players.isPlayer(entity) then
        return false
    end
    if caster.alliedWithPlayer == true then
        return true
    end
    return Players.isPlayer(caster) and not Players.friendlyFire()
end


function Players.alive()
    -- The players that arent dead, a new list each call
    local list = {}
    for i, player in ipairs(Players.all) do
        if not player:isDead() then
            table.insert(list, player)
        end
    end
    return list
end


function Players.targets()
    -- Everyone an enemy's own attacks can hit: the living players and the bound automatons that guard, a new list each call
    local list = Players.alive()
    for i, automaton in ipairs(map ~= nil and map.automatons ~= nil and map.automatons.list or {}) do
        if automaton:isGuard() and not automaton:isDead() then
            table.insert(list, automaton)
        end
    end
    return list
end


function Players.nearest(x, y, filter)
    -- Closest living player to love coordinates x, y and its distance, nil when none is alive
    -- filter(player, distance) can leave players out, like ones out of sight
    local best, bestDistance = nil, math.huge
    for i, player in ipairs(Players.all) do
        if not player:isDead() then
            local px, py = player.body:getWorldCenter()
            local d = distance(x, y, px, py)
            if d < bestDistance and (filter == nil or filter(player, d)) then
                best, bestDistance = player, d
            end
        end
    end
    return best, best ~= nil and bestDistance or nil
end


return Players
