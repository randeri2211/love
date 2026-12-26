local ManaShader = require "world_utils.manaShader"
local LeyLines = require "world_utils.leyLines"
local Players = require "entities.players"

-- The mana network(see docs/game-design: Mana network)
-- Nodes are blocks with manaNode(batteries, conduits and Mana Controllers), two nodes link when their edges are within MANA_NETWORK_REACH tiles,
-- and nodes linked to each other, directly or through others, are one network
-- Every network has an owner, the player who placed its nodes(networkOwner, their name, saved on the node): only the
-- owner connects new nodes and powered stations to it(see othersNear and Building.target), and a network
-- nobody owns yet belongs to the first player who connects to it
-- A network only works with its owner's Mana Controller in it(networkController, see blocks/manaController), a player has one:
-- without it the nodes keep their mana but nothing fills them, takes from them or joins through them(see isOn)
-- Each player joins their own network through the nearest node in their reach, its batteries are one buffer:
-- - while the player's mana is full, what they regenerate goes into the nearest battery with room instead of being lost
-- - batteries with "Feed the player" on pay the player's spells first(see available and pay), the pool pays the rest
-- Beams of the mana effect show the links(the fewest that join every node, not every pair in reach),
-- and the link to each player while mana moves through it
-- The map keeps every node and never unloads their chunks(see Map:trackNode), so a network works however big it is,
-- it is linked again only when a node is added or removed
local ManaNetwork = {}

local nodes = {}        -- Every node in the map
local networkOf = {}    -- Node -> the node that stands for its network(kept here, not on the blocks, so saving never sees it)
local links = {}        -- Pairs of nodes the beams join, {a, b}
local scanned = nil     -- What the links were made for: {map, version}
local owners = {}       -- Network(its root node) -> the name of the player who owns it, nil when nobody does yet
-- Player -> {attached = the node they are joined through(nil when none is in reach), batteries = their network's
-- batteries nearest to them first, beam = {time left, true when the mana flows to them}}, weak so a player who
-- leaves is forgotten
local joined = setmetatable({}, {__mode = "k"})
local flows = {}        -- Short beams from a node to a point where mana was just used: {node, x, y, time left}
local controllers = {} -- Network(its root node) -> the Mana Controller that keeps it on
local RATE_TIME = 1     -- Seconds a controller's mana in and out is counted over
local ratesIn = RATE_TIME
local taps = {}         -- Network(its root node) -> {rate = mana a second from ley lines, batteries = its batteries}


local function boxDistance(px, py, node)
    -- Tiles from a love point to the nearest edge of a node
    local x, y, w, h = node:box()
    local dx = math.max(x - px, 0, px - (x + w))
    local dy = math.max(y - py, 0, py - (y + h))
    return math.sqrt(dx * dx + dy * dy) / TILE_SIZE
end


local function nodeDistance(a, b)
    -- Tiles between the nearest edges of two nodes
    local ax, ay, aw, ah = a:box()
    local bx, by, bw, bh = b:box()
    local dx = math.max(ax - (bx + bw), 0, bx - (ax + aw))
    local dy = math.max(ay - (by + bh), 0, by - (ay + ah))
    return math.sqrt(dx * dx + dy * dy) / TILE_SIZE
end


local function stillThere(node)
    return map:get(node.mx, node.my) == node
end


local function nodeTiles(node)
    -- The tiles a node stands on(a battery four, a conduit one), as generator tile columns and rows
    local cells = node.cells ~= nil and node:cells() or {{node.mx, node.my}}
    local tiles = {}
    for i, cell in ipairs(cells) do
        local tx, ty = map:mapToTile(cell[1], cell[2])
        table.insert(tiles, {tx, ty})
    end
    return tiles
end


local function tapLeyLines()
    -- Every network gets the ley lines its nodes stand on, each line once however many of its nodes are on it
    taps = {}
    local found = {}    -- Network -> {line id -> rate}
    for i, node in ipairs(nodes) do
        local root = networkOf[node]
        taps[root] = taps[root] or {rate = 0, batteries = {}}
        if node.mana ~= nil then
            table.insert(taps[root].batteries, node)
        end
        for k, tile in ipairs(nodeTiles(node)) do
            local line = LeyLines.at(tile[1], tile[2], map.seed)
            if line ~= nil then
                found[root] = found[root] or {}
                found[root][line.id] = line.rate
            end
        end
    end
    for root, lineRates in pairs(found) do
        for id, rate in pairs(lineRates) do
            taps[root].rate = taps[root].rate + rate
        end
    end
end


function ManaNetwork.leyRate(node)
    -- Mana a second a node's network gets from ley lines
    local tap = networkOf[node] and taps[networkOf[node]]
    return tap and tap.rate or 0
end


function ManaNetwork.leyLineAt(node)
    -- The ley line a node stands on, nil for none
    for i, tile in ipairs(nodeTiles(node)) do
        local line = LeyLines.at(tile[1], tile[2], map.seed)
        if line ~= nil then
            return line
        end
    end
    return nil
end


local function link()
    -- Links every node of the map: every pair in reach is linked, a node's network is everything it links to(union find),
    -- and the beams are the shortest links that join each network(Kruskal)
    nodes, networkOf = {}, {}
    for block in pairs(map.manaNodes) do
        table.insert(nodes, block)
        networkOf[block] = block        -- Every node starts as its own network
    end

    local function find(node)
        while networkOf[node] ~= node do
            networkOf[node] = networkOf[networkOf[node]]
            node = networkOf[node]
        end
        return node
    end
    local candidates = {}
    for i = 1, #nodes do
        for j = i + 1, #nodes do
            local d = nodeDistance(nodes[i], nodes[j])
            if d <= MANA_NETWORK_REACH then
                table.insert(candidates, {nodes[i], nodes[j], d})
            end
        end
    end
    table.sort(candidates, function(a, b) return a[3] < b[3] end)
    links = {}
    for i, pair in ipairs(candidates) do
        local ra, rb = find(pair[1]), find(pair[2])
        if ra ~= rb then
            networkOf[rb] = ra
            table.insert(links, pair)
        end
    end
    for i, node in ipairs(nodes) do
        networkOf[node] = find(node)
    end
    -- A network's owner is the owner of its nodes(other players' nodes are never let in, see othersNear)
    owners = {}
    for i, node in ipairs(nodes) do
        local root = networkOf[node]
        if owners[root] == nil and node.networkOwner ~= nil then
            owners[root] = node.networkOwner
        end
    end
    controllers = {}
    for i, node in ipairs(nodes) do
        if node.networkController then
            controllers[networkOf[node]] = node
        end
    end
    for i, node in ipairs(nodes) do
        node.networkOn = controllers[networkOf[node]] ~= nil      -- Joined computers are told(see hearOn and network/liveSync)
    end
    tapLeyLines()
end


local function hearOn()
    -- A joined computer: its networks are on when the host says so of any of their nodes, the controller can be too far to see
    controllers = {}
    for i, node in ipairs(nodes) do
        if node.networkController or (node.networkOn and controllers[networkOf[node]] == nil) then
            controllers[networkOf[node]] = node
        end
    end
end


function ManaNetwork.isOn(node)
    -- Whether a node's network has its owner's Mana Controller
    return networkOf[node] ~= nil and controllers[networkOf[node]] ~= nil
end


function ManaNetwork.offHint(node)
    -- A line for the tooltip of a node whose network does nothing, "" when it works
    return ManaNetwork.isOn(node) and "" or "\nOff: needs your Mana Controller"
end


function ManaNetwork.controllerOf(owner)
    -- The Mana Controller of a player by name, nil when they have none(a joined computer only knows those it can see)
    for node in pairs(map.manaNodes) do
        if node.networkController and node.networkOwner == owner then
            return node
        end
    end
    return nil
end


function ManaNetwork.capacityOf(node)
    return node.capacity or MANA_BATTERY_CAPACITY
end


local function count(node, amount)
    -- Mana that went into(above 0) or out of a node, for its controller's screen
    local controller = controllers[networkOf[node]]
    if controller ~= nil then
        controller.gained = (controller.gained or 0) + math.max(0, amount)
        controller.spent = (controller.spent or 0) + math.max(0, -amount)
    end
end


local function change(node, amount)
    node.mana = node.mana + amount
    count(node, amount)
end


function ManaNetwork.ownerOf(node)
    -- The name of the player whose network a node is in, nil when nobody owns it yet
    return networkOf[node] and owners[networkOf[node]]
end


function ManaNetwork.ownedBy(node, who)
    -- True when a player may use a node's network: it is theirs, or nobody owns it yet
    local owner = ManaNetwork.ownerOf(node)
    return owner == nil or (who ~= nil and who.name == owner)
end


function ManaNetwork.othersNear(who, x, y, w, h)
    -- True when a love box is in reach of a node of another player's network, so placing a node or powered
    -- station there would connect it to that network(see Building.target)
    for i, node in ipairs(nodes) do
        local owner = ManaNetwork.ownerOf(node)
        if owner ~= nil and owner ~= who.name and stillThere(node) then
            local nx, ny, nw, nh = node:box()
            local dx = math.max(nx - (x + w), 0, x - (nx + nw))
            local dy = math.max(ny - (y + h), 0, y - (ny + nh))
            if math.sqrt(dx * dx + dy * dy) / TILE_SIZE <= MANA_NETWORK_REACH then
                return true
            end
        end
    end
    return false
end


local function stateOf(who)
    joined[who] = joined[who] or {batteries = {}}
    return joined[who]
end


local function join(who, px, py)
    -- A player's network: the nearest node of a network they may use in reach, and its batteries, nearest first
    local state = stateOf(who)
    state.attached = nil
    local best = math.huge
    for i, node in ipairs(nodes) do
        local d = boxDistance(px, py, node)
        if d <= MANA_NETWORK_REACH and d < best and ManaNetwork.isOn(node) and stillThere(node) and ManaNetwork.ownedBy(node, who) then
            state.attached, best = node, d
        end
    end
    state.batteries = {}
    if state.attached == nil then
        return
    end
    local found = {}
    for i, node in ipairs(nodes) do
        if networkOf[node] == networkOf[state.attached] and node.mana ~= nil and stillThere(node) then
            table.insert(found, {battery = node, distance = boxDistance(px, py, node)})
        end
    end
    table.sort(found, function(a, b) return a.distance < b.distance end)
    for i, f in ipairs(found) do
        state.batteries[i] = f.battery
    end
end


local function showBeam(state, toPlayer)
    state.beam = {MANA_BEAM_LINGER, toPlayer}
end


local function deposit(state, amount)
    -- Puts mana into the batteries of a player's network, nearest first, what doesnt fit is lost
    for i, battery in ipairs(state.batteries) do
        if amount <= 0 then
            return
        end
        local take = math.min(ManaNetwork.capacityOf(battery) - battery.mana, amount)
        if take > 0 then
            change(battery, take)
            amount = amount - take
            showBeam(state, false)
        end
    end
end


function ManaNetwork.follow(dt, host)
    -- Links the nodes and finds each player's network around them. All a joined computer does: the host moves the mana and
    -- says how much every battery holds(see network/liveSync)
    for who, state in pairs(joined) do
        if state.beam ~= nil then
            state.beam[1] = state.beam[1] - dt
            if state.beam[1] <= 0 then
                state.beam = nil
            end
        end
    end
    for i = #flows, 1, -1 do
        flows[i][4] = flows[i][4] - dt
        if flows[i][4] <= 0 then
            table.remove(flows, i)
        end
    end
    -- Linked first, machines use their network wherever the players are(see drain)
    if scanned == nil or scanned.map ~= map or scanned.version ~= map.nodesVersion then
        link()
        scanned = {map = map, version = map.nodesVersion}
    end
    if not host then
        hearOn()
    end
    for i, who in ipairs(Players.all) do
        if who:isDead() then
            local state = stateOf(who)
            state.attached, state.batteries = nil, {}
        else
            local px, py = who.body:getWorldCenter()
            join(who, px, py)
        end
    end
end


function ManaNetwork.update(dt)
    -- Fills the batteries: from the ley lines, and with the regen of players whose mana is full
    ManaNetwork.follow(dt, true)
    -- Ley lines fill the batteries of the networks on them, wherever they are
    for root, tap in pairs(taps) do
        if tap.rate > 0 and controllers[root] ~= nil then
            local amount = tap.rate * dt
            for i, battery in ipairs(tap.batteries) do
                if amount <= 0 then
                    break
                end
                if stillThere(battery) then
                    local take = math.min(ManaNetwork.capacityOf(battery) - battery.mana, amount)
                    change(battery, take)
                    amount = amount - take
                end
            end
        end
    end
    for i, who in ipairs(Players.all) do
        local bar = who.manaBar
        if not who:isDead() and bar.currentMana >= bar.maxMana and bar.manaRegen > 0 then
            deposit(stateOf(who), bar.manaRegen * dt)
        end
    end
    -- What went in and out, a second
    ratesIn = ratesIn - dt
    if ratesIn <= 0 then
        local time = RATE_TIME - ratesIn
        ratesIn = RATE_TIME
        for root, controller in pairs(controllers) do
            controller.gainRate, controller.spendRate = (controller.gained or 0) / time, (controller.spent or 0) / time
            controller.gained, controller.spent = 0, 0
        end
    end
end


function ManaNetwork.batteriesOf(node)
    -- What holds the mana of a node's network, nearest to the node first. None while it is off
    local found = {}
    if not ManaNetwork.isOn(node) then
        return found
    end
    local x, y, w, h = node:box()
    local cx, cy = x + w / 2, y + h / 2
    for i, other in ipairs(nodes) do
        if other.mana ~= nil and networkOf[other] ~= nil and networkOf[other] == networkOf[node] and stillThere(other) then
            table.insert(found, {battery = other, distance = boxDistance(cx, cy, other)})
        end
    end
    table.sort(found, function(a, b) return a.distance < b.distance end)
    local list = {}
    for i, f in ipairs(found) do
        list[i] = f.battery
    end
    return list
end


function ManaNetwork.stored(node)
    -- All the mana in a node's network
    local total = 0
    for i, battery in ipairs(ManaNetwork.batteriesOf(node)) do
        total = total + battery.mana
    end
    return total
end


function ManaNetwork.take(node, amount)
    -- Takes up to amount from a node's network, nearest battery first, and returns what it got
    local got = 0
    for i, battery in ipairs(ManaNetwork.batteriesOf(node)) do
        local take = math.min(battery.mana, amount - got)
        change(battery, -take)
        got = got + take
        if got >= amount then
            break
        end
    end
    return got
end


function ManaNetwork.drain(node, amount)
    -- A machine takes mana from its network: all or nothing, true when the network had it all and paid it
    if ManaNetwork.stored(node) < amount then
        return false
    end
    ManaNetwork.take(node, amount)
    return true
end


function ManaNetwork.nodeNear(x, y)
    -- The nearest node of a working network whose edge is within reach of a love point, nil when none is
    -- and then true when there is one that is off
    local best, bestDistance, off = nil, math.huge, false
    for i, node in ipairs(nodes) do
        local d = boxDistance(x, y, node)
        if d <= MANA_NETWORK_REACH and d < bestDistance and stillThere(node) then
            if ManaNetwork.isOn(node) then
                best, bestDistance = node, d
            else
                off = true
            end
        end
    end
    return best, best == nil and off
end


function ManaNetwork.flow(node, x, y)
    -- Shows a short beam from a node to a love point, where its mana was just used
    table.insert(flows, {node, x, y, MANA_BEAM_LINGER})
end


function ManaNetwork.inReach(who)
    -- The batteries in a player's network(the local player's by default), nearest first
    who = who or Players.localPlayer
    return who ~= nil and stateOf(who).batteries or {}
end


local function feeding(who)
    -- The batteries that pay a player's spells, nearest first
    local list = {}
    for i, battery in ipairs(stateOf(who).batteries) do
        if battery.feedPlayer and battery.mana > 0 and stillThere(battery) then
            table.insert(list, battery)
        end
    end
    return list
end


function ManaNetwork.available(caster)
    -- Mana a caster can spend: its own, and for a player the batteries feeding them
    local mana = caster.manaBar.currentMana
    if Players.isPlayer(caster) then
        for i, battery in ipairs(feeding(caster)) do
            mana = mana + battery.mana
        end
        -- And its blood(a Blood Quill), down to BLOOD_CAST_FLOOR of its health
        local blood = caster:perk("bloodCast")
        if blood ~= nil then
            mana = mana + math.max(0, caster.hpBar.currentHP - caster.hpBar.maxHP * BLOOD_CAST_FLOOR) / blood
        end
    end
    return mana
end


function ManaNetwork.pay(caster, amount)
    -- Takes the mana of a cast, a player's from the batteries feeding them first(check available before)
    if Players.isPlayer(caster) then
        local state = stateOf(caster)
        for i, battery in ipairs(feeding(caster)) do
            local take = math.min(battery.mana, amount)
            change(battery, -take)
            amount = amount - take
            showBeam(state, true)
            if amount <= 0 then
                return
            end
        end
    end
    -- What its mana doesnt cover comes out of its health(see available)
    local blood = Players.isPlayer(caster) and caster:perk("bloodCast")
    if blood and amount > caster.manaBar.currentMana then
        local missing = amount - math.max(0, caster.manaBar.currentMana)
        amount = amount - missing
        caster.hpBar.currentHP = math.max(1, caster.hpBar.currentHP - missing * blood)
    end
    caster.manaBar.currentMana = caster.manaBar.currentMana - amount
end


function ManaNetwork.draw()
    -- World space, over the light: the links between nodes, and the link to each player while mana moves through it
    for i, link in ipairs(links) do
        if stillThere(link[1]) and stillThere(link[2]) then
            local ax, ay = link[1]:beamPoint()
            local bx, by = link[2]:beamPoint()
            if ManaNetwork.isOn(link[1]) then
                ManaShader.beam(ax, ay, bx, by, MANA_LINK_WIDTH)
            else        -- Joined but without a controller: a thin line without mana
                love.graphics.setColor(MANA_BRIGHT_COLOR[1], MANA_BRIGHT_COLOR[2], MANA_BRIGHT_COLOR[3], 0.25)
                love.graphics.setLineWidth(1)
                love.graphics.line(ax, ay, bx, by)
                love.graphics.setColor(1, 1, 1, 1)
            end
        end
    end
    for i, flow in ipairs(flows) do
        if stillThere(flow[1]) then
            local nx, ny = flow[1]:beamPoint()
            ManaShader.beam(nx, ny, flow[2], flow[3], MANA_LINK_WIDTH)
        end
    end
    for who, state in pairs(joined) do
        local node = state.attached
        if state.beam ~= nil and node ~= nil and stillThere(node) and Players.isPlayer(who) and not who:isDead() then
            local px, py = who.body:getWorldCenter()
            local nx, ny = node:beamPoint()
            if state.beam[2] then
                ManaShader.beam(nx, ny, px, py, MANA_BEAM_WIDTH)
            else
                ManaShader.beam(px, py, nx, ny, MANA_BEAM_WIDTH)
            end
        end
    end
end

return ManaNetwork
