local Pathfinder = require "world_utils.pathfinder"
local Players = require "entities.players"
local Equipment = require "components.equipment"
local Equipments = require "items.equipments"
local Spell = require "magic.spell"
local ManaNetwork = require "world_utils.manaNetwork"
local Inventory = require "components.inventory"
local Inventories = require "items.inventories"
local Orders = require "items.orders"

-- An Automaton Core in a slot of its owner's Mana Controller(see blocks/manaController and docs/game-design: Bound
-- automatons): it makes its automaton(see entities/automaton), holds the area it works in and what is known about the ways
-- through that area, worked out a little each step and again when a block there changes
-- Its spot(mx, my) is the middle of that area, a place its owner picked near their mana network(the controller at first),
-- radius tiles each way. It runs while its spot does: near a player or in a running chunk(see Simulation.runsAt)
-- It also keeps what its owner gave the automaton: AUTOMATON_SPELLS spells(one) from their spellbook, and gear. When the
-- automaton falls the core makes it again after AUTOMATON_REFORM seconds, with all of it
-- jobs is the order its owner wants its work done in, any of it can be turned off: {kind = "guard"|"harvest"|"grow"|"craft",
-- on} each. The spells it knows unlock them(see can), crafting it always knows
-- points are the places its automaton walks between when it has nothing to do, in order and then from the first again:
-- {dx, dy} each, tiles from the spot. One is a post it stands at, without any it walks wherever it likes
-- orders are what it makes(see items/orders and entities/automatonWork), carried is what it has in its hands
-- Its item says what it can do(automatonCore, see items/automatonCores): a better one lets its automaton go further, remember
-- more orders and carry more. How strong the automaton is comes from its owner's level, its gear and its spell
local AutomatonCore = {}
AutomatonCore.__index = AutomatonCore

local FALL = 6          -- Tiles under a click the ground for a point is looked for
local AROUND = 3        -- Tiles from the spot its automaton's first place to stand is looked for


function AutomatonCore.new(name, controller, index)
    -- name is its item, index its slot in the controller. Fresh ones work around the controller
    local core = setmetatable({}, AutomatonCore)
    core.name = name
    core.controller = controller
    core.index = index
    core.info = ITEM_REGISTRY[name].automatonCore
    core.radius = math.min(AUTOMATON_RADIUS, core.info.range)
    core.level = 1              -- Its automaton's, from its owner's when they were last here
    core.resting = false        -- No mana for its upkeep, its automaton is called back until there is
    core.spells = {}            -- What it was taught: {name, spell} each
    core.equipment = Equipment()
    core.jobs = AutomatonCore.newJobs()
    core.points = {}
    core.orders = {}
    core.harvestTo = false      -- The chest its harvest goes to, {x, y}, false for any
    core.carried = Inventory(core.info.carry)
    core.width, core.height = TILE_SIZE, TILE_SIZE
    core:setSpot(controller.mx, controller.my)

    return core
end


function AutomatonCore:ownerName()
    return self.controller.networkOwner
end


function AutomatonCore:setSpot(mx, my)
    -- Moves its area to a map cell, its automaton starts again there
    if mx == self.mx and my == self.my then
        return
    end
    self:release()
    self.ground, self.reform = nil, nil
    self.mx, self.my = mx, my
    local tx, ty = map:mapToTile(mx, my)
    self.x, self.y = tx * TILE_SIZE, ty * TILE_SIZE
    self.points = {}        -- They were around the old one
end


function AutomatonCore:atController()
    return self.mx == self.controller.mx and self.my == self.controller.my
end


function AutomatonCore:pickSpot(tx, ty)
    -- A click on a tile while its spot is picked: there or on the floor under it. Returns false and why when it cant
    local x, y = self:groundAt(tx, ty)
    if x == nil then
        return false, "It cant stand there"
    end
    if self:networkAt((x + 0.5) * TILE_SIZE, (y + 0.5) * TILE_SIZE) == nil then
        return false, "Too far from your mana network"
    end
    self:setSpot(loveToMap(x * TILE_SIZE, y * TILE_SIZE))
    return true
end


function AutomatonCore.newJobs(data)
    -- The jobs in their order, from saved ones when there are any: every kind once, ones it doesnt have at the end
    local jobs, has = {}, {}
    local function add(kind, on)
        for i, known in ipairs(AUTOMATON_JOBS) do
            if kind == known and not has[kind] then
                has[kind] = true
                table.insert(jobs, {kind = kind, on = on})
            end
        end
    end
    for i, job in ipairs(type(data) == "table" and data or {}) do
        if type(job) == "table" then
            add(job.kind, job.on ~= false)
        end
    end
    for i, kind in ipairs(AUTOMATON_JOBS) do
        add(kind, true)
    end
    return jobs
end


function AutomatonCore:can(kind)
    -- Whether its automaton knows how to do a job
    if kind == "guard" then
        return self:guards()
    end
    return kind == "craft" or self:farms(kind)
end


function AutomatonCore:does(kind)
    return self:rank(kind) < math.huge
end


function AutomatonCore:rank(kind)
    -- Where a job comes in the order, 1 is first. math.huge for one it cant do or that is turned off
    for i, job in ipairs(self.jobs) do
        if job.kind == kind then
            return job.on and self:can(kind) and i or math.huge
        end
    end
    return math.huge
end


function AutomatonCore:raise(kind)
    -- Moves a job over the one shown above it, past the ones its automaton doesnt know
    for i, job in ipairs(self.jobs) do
        if job.kind == kind then
            local to = i - 1
            while to > 1 and not self:can(self.jobs[to].kind) do
                to = to - 1
            end
            if to >= 1 then
                table.insert(self.jobs, to, table.remove(self.jobs, i))
            end
            return
        end
    end
end


function AutomatonCore:turn(kind, on)
    for i, job in ipairs(self.jobs) do
        if job.kind == kind and job.on ~= on then
            job.on = on
            self:changed()
        end
    end
end


function AutomatonCore:tilePos()
    return math.floor(self.x / TILE_SIZE), math.floor(self.y / TILE_SIZE)
end


function AutomatonCore:area()
    -- The tiles its automaton stays in: {x1, y1, x2, y2}
    local tx, ty = self:tilePos()
    return {tx - self.radius, ty - self.radius, tx + self.radius, ty + self.radius}
end


function AutomatonCore.grid()
    -- The map as the route search sees it
    local LiftBlock = BLOCK_REGISTRY.Lift
    local function at(tx, ty)
        return map:blockAt(tx * TILE_SIZE, ty * TILE_SIZE)
    end
    return {
        solid = function(tx, ty)
            local block = at(tx, ty)
            return block ~= nil and block.solid
        end,
        platform = function(tx, ty)
            local block = at(tx, ty)
            return block ~= nil and block.platform == true
        end,
        lift = function(tx, ty)
            return LiftBlock.over(tx, ty) ~= nil
        end,
    }
end


function AutomatonCore:pointTile(point)
    local tx, ty = self:tilePos()
    return tx + point.dx, ty + point.dy
end


function AutomatonCore:pointNear(tx, ty)
    -- The point at a tile or right beside it, nil for none
    for i, point in ipairs(self.points) do
        local px, py = self:pointTile(point)
        if math.abs(px - tx) <= 1 and math.abs(py - ty) <= 1 then
            return i
        end
    end
    return nil
end


function AutomatonCore:groundAt(tx, ty)
    -- Where a body stands that is put in that tile: there or on the floor under it, nil when there is none near
    -- Joined computers have no survey, so this looks at the map alone
    self.ground = self.ground or Pathfinder.new(AutomatonCore.grid(), AUTOMATON_BODY)
    for y = ty, ty + FALL do
        if self.ground:onFloor(tx, y) then
            return tx, y
        end
        if y > ty and self.ground.grid.solid(tx, y) then
            return nil
        end
    end
    return nil
end


function AutomatonCore:mark(tx, ty)
    -- A click on a tile while its points are set: takes the point there away, else adds one after the last
    -- Returns false and why when it cant
    local x, y = self:groundAt(tx, ty)
    local near = self:pointNear(tx, ty) or (x ~= nil and self:pointNear(x, y) or nil)
    if near ~= nil then
        table.remove(self.points, near)
        return true
    end
    if #self.points >= AUTOMATON_POINTS then
        return false, "It remembers " .. AUTOMATON_POINTS .. " points, click one to take it away"
    end
    if x == nil then
        return false, "It cant stand there"
    end
    local area = self:area()
    if x < area[1] or x > area[3] or y < area[2] or y > area[4] then
        return false, "That is outside its area"
    end
    local cx, cy = self:tilePos()
    table.insert(self.points, {dx = x - cx, dy = y - cy})
    return true
end


function AutomatonCore:findHome()
    -- Where its automaton stands at home: the nearest place to stand to the spot
    local tx, ty = self:tilePos()
    local best, bestFar = nil, math.huge
    for dx = -AROUND, AROUND do
        for dy = -AROUND, AROUND do
            local far = math.abs(dx) + math.abs(dy)
            if far < bestFar and self.finder:onFloor(tx + dx, ty + dy) then
                best, bestFar = {tx = tx + dx, ty = ty + dy}, far
            end
        end
    end
    return best
end


function AutomatonCore:plan(dt)
    -- Learns its area. The last finished survey is used until the new one is done
    if self.finder == nil then
        self.finder = Pathfinder.new(AutomatonCore.grid(), AUTOMATON_BODY)
        self.stale = 0
        map.watchers[self] = function(x, y)
            local tx, ty = map:mapToTile(x, y)
            local cx, cy = self:tilePos()
            local near = self.radius + LIFT_HEIGHT + 2
            if math.abs(tx - cx) <= near and math.abs(ty - cy) <= near then
                self.finder:changed(tx, ty)
                self.stale = AUTOMATON_LEARN_DELAY     -- Building a wall is many blocks, not a new survey for each
            end
        end
    end
    if self.stale ~= nil then
        self.stale = self.stale - dt
        if self.stale <= 0 then
            self.stale = nil
            self.home = self:findHome()
            self.surveying = self.home and self.finder:survey(self.home.tx, self.home.ty, self:area()) or nil
            if self.home == nil then
                self.survey = nil
            end
        end
    end
    if self.surveying ~= nil and self.surveying:step(AUTOMATON_SURVEY_NODES) then
        self.survey, self.surveying = self.surveying, nil
    end
end


function AutomatonCore:master()
    -- The player it is bound to, nil while they arent in the world
    for i, player in ipairs(Players.all) do
        if player.name == self:ownerName() then
            return player
        end
    end
    return nil
end


function AutomatonCore.levelFor(player)
    return math.max(1, math.floor((player.level or 1) * AUTOMATON_LEVEL_SHARE + 0.5))
end


function AutomatonCore:canWear(slot, stack)
    -- Armor and what the hands hold, trinkets stay with players
    if stack == nil or not Equipments.fits(slot, stack, self.equipment) then
        return false, "That doesnt go there"
    end
    return true
end


function AutomatonCore:canTeach(spell, level)
    -- Whether its automaton can learn a spell, or false and why
    if spell.core == "Self" or spell.core == "Block" then
        return false, "It cant cast " .. spell.core .. " spells"
    end
    local complexity = spell:getParams().complexity
    local most = ENTITY_REGISTRY.Automaton.statsAt(level or self.level, self.equipment).maxComplexity
    if complexity > most then
        return false, string.format("Too complex: %d, it takes up to %d", complexity, most)
    end
    return true
end


function AutomatonCore:teach(name, spell)
    -- A copy, the owner's own spell can change without it. When it knows as many as it can, the last one makes room
    while #self.spells >= AUTOMATON_SPELLS do
        table.remove(self.spells)
    end
    table.insert(self.spells, {name = name, spell = Spell.fromData(spell:toData())})
    self:changed()
end


function AutomatonCore:forget(index)
    table.remove(self.spells, index)
    self:changed()
end


function AutomatonCore:changed()
    -- Its automaton takes on what it holds now
    if self.automaton ~= nil and not self.automaton.dying then
        self.automaton:learn(self.level, self.equipment, self.spells, self:does("guard"))
    end
end


function AutomatonCore:hasOrder(order)
    -- True while it still has an order like that(its screen changes them, and a joined player's makes them anew)
    for i, each in ipairs(self.orders) do
        if Orders.same(each, order) then
            return true
        end
    end
    return false
end


function AutomatonCore:guards()
    for i, entry in ipairs(self.spells) do
        if ENTITY_REGISTRY.Automaton.fights(entry.spell) then
            return true
        end
    end
    return false
end


function AutomatonCore:farms(kind)
    -- Whether it was taught a spell with Grow or Harvest(kind "grow" or "harvest", either without one)
    for i, entry in ipairs(self.spells) do
        local params = entry.spell:getParams()
        if (kind ~= "harvest" and params.grow > 0) or (kind ~= "grow" and params.harvest > 0) then
            return true
        end
    end
    return false
end


function AutomatonCore:feed(dt)
    -- Its owner's mana network fills its automaton's mana, when a node is in reach of the spot
    local mana = self.automaton.manaBar
    if mana.currentMana >= mana.maxMana then
        return
    end
    local node = self:network()
    if node == nil then
        return
    end
    local got = ManaNetwork.take(node, math.min(AUTOMATON_MANA_FILL * dt, mana.maxMana - mana.currentMana))
    mana.currentMana = mana.currentMana + got
    self.beamIn = (self.beamIn or 0) - dt
    if got > 0 and self.beamIn <= 0 then
        self.beamIn = 0.5
        local x, y = self.automaton.body:getWorldCenter()
        local nx, ny = node:beamPoint()
        if distance(x, y, nx, ny) <= MANA_NETWORK_REACH * 2 * TILE_SIZE then      -- No beam across the whole base
            ManaNetwork.flow(node, x, y)
        end
    end
end


function AutomatonCore:network()
    -- The node its automaton is kept and filled from: near the spot, in its owner's network. nil for none
    return self:networkAt(self.x + self.width / 2, self.y + self.height / 2)
end


function AutomatonCore:networkAt(x, y)
    local node = ManaNetwork.nodeNear(x, y)
    if node ~= nil and ManaNetwork.ownedBy(node, {name = self:ownerName()}) then
        return node
    end
    return nil
end


function AutomatonCore:isFree()
    -- The first core of a controller needs no upkeep
    return self.controller:firstCore() == self
end


function AutomatonCore:keep(dt)
    -- Pays its automaton's upkeep once a second, returns whether it can stay
    if self:isFree() then
        self.resting = false
        return true
    end
    self.upkeepIn = (self.upkeepIn or 0) - dt
    if self.upkeepIn > 0 then
        return not self.resting
    end
    self.upkeepIn = 1
    local node = self:network()
    if node ~= nil and ManaNetwork.stored(node) >= AUTOMATON_UPKEEP * (self.resting and AUTOMATON_WAKE or 1) then
        ManaNetwork.take(node, AUTOMATON_UPKEEP)
        self.resting = false
    elseif not self.resting then
        self.resting = true
        require("world_utils.popups").add("Needs mana", self.x + self.width / 2, self.y, AUTOMATON_COLOR)
    end
    return not self.resting
end


function AutomatonCore:setLevel(level)
    if level ~= self.level then
        self.level = level
        self:changed()
    end
end


function AutomatonCore:update(dt)
    -- From its controller, while its spot runs
    self:plan(dt)
    local owner = self:master()
    if self.automaton ~= nil and self.automaton.body:isDestroyed() then
        self.automaton = nil
        self.reform = AUTOMATON_REFORM
        require("world_utils.popups").add("Back in " .. AUTOMATON_REFORM .. " s", self.x + self.width / 2, self.y, AUTOMATON_COLOR)
    end
    if self.reform ~= nil then
        self.reform = self.reform - dt
        if self.reform > 0 then
            return
        end
        self.reform = nil
    end
    if not self:keep(dt) then
        if self.automaton ~= nil then
            self.automaton:destroy()
            self.automaton = nil
        end
        return
    end
    if self.automaton == nil and self.home ~= nil then
        local x, feet = (self.home.tx + 0.5) * TILE_SIZE, (self.home.ty + 1) * TILE_SIZE
        self.automaton = ENTITY_REGISTRY.Automaton:new(x, feet - PLAYER_HEIGHT / 2)
        self.automaton.core = self
        map.automatons:add(self.automaton)
        self:changed()
    end
    if self.automaton ~= nil then
        self.automaton.owner = owner       -- Its kills are theirs(see Entity:killer)
        self:feed(dt)
        self.automaton:update(dt)
    end
end


function AutomatonCore:release()
    -- It was taken out, moved, or the chunk of its spot is put away: so is its automaton(see Automatons:update)
    if self.automaton ~= nil then
        self.automaton:destroy()
        self.automaton = nil
    end
    map.watchers[self] = nil
    self.finder, self.home, self.survey, self.surveying = nil, nil, nil, nil
end


function AutomatonCore:isPlaced()
    -- Still in its controller, which is still there, with its spot loaded
    local controller = self.controller
    local _, loaded = map:peek(self.mx, self.my)
    return loaded and controller.cores[self.index] == self and map:peek(controller.mx, controller.my) == controller
end


function AutomatonCore:hasContents()
    -- The gear, so it isnt lost with the core. The spells are only copies
    for slot, stack in pairs(self.equipment) do
        if stack then
            return true
        end
    end
    return false
end


local function savedPoints(data, range)
    -- Its points as plain data, broken ones left out
    local points = {}
    for i, point in ipairs(type(data) == "table" and data or {}) do
        local dx, dy = type(point) == "table" and tonumber(point.dx), type(point) == "table" and tonumber(point.dy)
        if dx and dy and math.abs(dx) <= range and math.abs(dy) <= range and #points < AUTOMATON_POINTS then
            table.insert(points, {dx = math.floor(dx), dy = math.floor(dy)})
        end
    end
    return points
end


function AutomatonCore:saveData()
    -- Its settings and what it was given, all of it its screen's to change. Its automaton is made again at home
    local spells = {}
    for i, entry in ipairs(self.spells) do
        spells[i] = {name = entry.name, spell = entry.spell:toData()}
    end
    return {
        name = self.name, spot = {x = self.mx, y = self.my}, radius = self.radius, points = savedPoints(self.points, self.info.range),
        spells = spells, equipment = Equipments.toData(self.equipment), orders = Orders.toData(self.orders),
        harvestTo = self.harvestTo, jobs = AutomatonCore.newJobs(self.jobs),
    }
end


function AutomatonCore:workData()
    -- What it does on its own, a screen never changes it(see ManaController.netVolatile)
    return {name = self.name, resting = self.resting, carried = Inventories.toData(self.carried)}
end


function AutomatonCore:loadWork(data)
    self.resting = data.resting == true
    self.carried = Inventories.fromData(data.carried, self.info.carry)
end


function AutomatonCore:load(data)
    local spot = type(data.spot) == "table" and data.spot or {}
    local mx, my = tonumber(spot.x), tonumber(spot.y)
    if mx and my and math.abs(mx) < 1e6 and my >= 1 and my <= map.height then
        self:setSpot(math.floor(mx), math.floor(my))
    end
    local radius = math.floor(tonumber(data.radius) or AUTOMATON_RADIUS)
    self:setRadius(radius)
    self.equipment = Equipments.fromData(type(data.equipment) == "table" and data.equipment or {})
    self.orders = Orders.fromData(data.orders, self.info.orders)
    self.jobs = AutomatonCore.newJobs(data.jobs)
    self.points = savedPoints(data.points, self.info.range)
    local to = type(data.harvestTo) == "table" and data.harvestTo or {}
    self.harvestTo = tonumber(to.x) and tonumber(to.y) and {x = tonumber(to.x), y = tonumber(to.y)} or false
    self.spells = {}
    for i, entry in ipairs(type(data.spells) == "table" and data.spells or {}) do
        if i <= AUTOMATON_SPELLS and type(entry) == "table" and type(entry.spell) == "table" then
            local ok, spell = pcall(Spell.fromData, entry.spell)
            if ok and spell.core ~= "Self" and spell.core ~= "Block" then
                table.insert(self.spells, {name = tostring(entry.name or "Spell"), spell = spell})
            end
        end
    end
    self:changed()
end


function AutomatonCore:setRadius(radius)
    radius = math.max(AUTOMATON_MIN_RADIUS, math.min(self.info.range, radius))
    if radius ~= self.radius then
        self.radius = radius
        self.stale = self.finder ~= nil and 0 or self.stale
    end
end


return AutomatonCore
