local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Items = require "items.items"
local Pathfinder = require "world_utils.pathfinder"
local Players = require "entities.players"
local Equipment = require "components.equipment"
local Equipments = require "items.equipments"
local Spell = require "magic.spell"
local ManaNetwork = require "world_utils.manaNetwork"
local Inventory = require "components.inventory"
local Inventories = require "items.inventories"
local Orders = require "items.orders"

-- The home of a bound helper(see docs/game-design: Bound helpers and entities/helper): it makes its helper, holds the
-- area it works in(radius tiles each way, set in its screen, see ui/bindingPanel) and what is known about the ways
-- through that area, worked out a little each step and again when a block there changes
-- Its helper lives while the stone runs: near a player or in a running chunk(see world_utils/simulation)
-- It also keeps what its owner gave the helper: HELPER_SPELLS spells(one) from their spellbook, and gear. When the
-- helper falls the stone makes it again after HELPER_REFORM seconds, with all of it
-- jobs is the order its owner wants its work done in, any of it can be turned off: {kind = "guard"|"harvest"|"grow"|"craft",
-- on} each. The spells it knows unlock them(see can), crafting it always knows
-- points are the places its helper walks between when it has nothing to do, in order and then from the first again:
-- {dx, dy} each, tiles from the stone. One is a post it stands at, without any it walks wherever it likes
-- orders are what it makes(see items/orders and entities/helperWork), carried is what it has in its hands
-- There is one of every metal(see STONES): a better one lets its helper go further, remember more orders and carry more.
-- How strong the helper is comes from its owner's level, its gear and its spell, never from the stone
local BindingStone = Block:new()
Block.asBackground(BindingStone)
BindingStone.netVolatile = {boundTo = true, level = true, carried = true, free = true, resting = true}   -- A screen never changes these(see network/screenSync)
BindingStone.netLive = {"level", "free", "resting"}      -- What the host tells everyone as it changes(see network/liveSync)
BindingStone.panel = "ui.bindingPanel"      -- What interacting opens(see CharacterScreen:blockPanel)

-- Stones by block name: how many tiles each way their helper may go, the orders they remember, the stacks it carries, how
-- sturdy they are, and a light for the ones that glow
-- recipes: each one is the stone before it bound in metal, like chests
local STONES = {
    {name = "CopperBindingStone", tile = "copperBindingStone", range = 10, orders = 2, carry = 6, hp = 15,
        recipes = {{station = "Forge", tier = 2, category = "Magic",
            inputs = {{item = "Stone", count = 10}, {item = "CopperBar", count = 4}, {item = "ArcaneDust", count = 2}}}}},
    {name = "IronBindingStone", tile = "ironBindingStone", range = 24, orders = 4, carry = 12, hp = 25,
        recipes = {{station = "Forge", tier = 3, category = "Magic",
            inputs = {{item = "CopperBindingStone", count = 1}, {item = "IronBar", count = 4}, {item = "ArcaneDust", count = 2}}}}},
    {name = "ArcaniteBindingStone", tile = "arcaniteBindingStone", range = 32, orders = 6, carry = 20, hp = 35, light = {0.12, 0.3, 0.4},
        recipes = {{station = "Forge", tier = 5, category = "Magic",
            inputs = {{item = "IronBindingStone", count = 1}, {item = "ArcaniteBar", count = 4}, {item = "ArcaneDust", count = 4}}}}},
}

local FALL = 6          -- Tiles under a click the ground for a point is looked for
local FREE_WAIT = 1     -- Seconds a stone waits for the owner's free one to load before it becomes that itself
local AROUND = 3        -- Tiles from the stone its helper's first place to stand is looked for


function BindingStone:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.info.name
    block.tile = self.info.tile
    block.hpBar = HPBar(self.info.hp, self.info.hp, 0)
    block.radius = math.min(HELPER_RADIUS, self.info.range)
    block.boundTo = false       -- The name of the player it belongs to
    block.level = 1             -- Its helper's, from its owner's when they were last here
    block.free = false          -- Its owner's first helper, without upkeep
    block.resting = false       -- No mana for its upkeep, its helper is called back until there is
    block.spells = {}           -- What it was taught: {name, spell} each
    block.equipment = Equipment()
    block.jobs = BindingStone.newJobs()
    block.points = {}
    block.orders = {}
    block.harvestTo = false     -- The chest its harvest goes to, {x, y}, false for any
    block.carried = Inventory(self.info.carry)

    return block
end


function BindingStone.newJobs(data)
    -- The jobs in their order, from saved ones when there are any: every kind once, ones it doesnt have at the end
    local jobs, has = {}, {}
    local function add(kind, on)
        for i, known in ipairs(HELPER_JOBS) do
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
    for i, kind in ipairs(HELPER_JOBS) do
        add(kind, true)
    end
    return jobs
end


function BindingStone:can(kind)
    -- Whether its helper knows how to do a job
    if kind == "guard" then
        return self:guards()
    end
    return kind == "craft" or self:farms(kind)
end


function BindingStone:does(kind)
    return self:rank(kind) < math.huge
end


function BindingStone:rank(kind)
    -- Where a job comes in the order, 1 is first. math.huge for one it cant do or that is turned off
    for i, job in ipairs(self.jobs) do
        if job.kind == kind then
            return job.on and self:can(kind) and i or math.huge
        end
    end
    return math.huge
end


function BindingStone:raise(kind)
    -- Moves a job over the one shown above it, past the ones its helper doesnt know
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


function BindingStone:turn(kind, on)
    for i, job in ipairs(self.jobs) do
        if job.kind == kind and job.on ~= on then
            job.on = on
            self:changed()
        end
    end
end


function BindingStone:tilePos()
    return math.floor(self.x / TILE_SIZE), math.floor(self.y / TILE_SIZE)
end


function BindingStone:area()
    -- The tiles its helper stays in: {x1, y1, x2, y2}
    local tx, ty = self:tilePos()
    return {tx - self.radius, ty - self.radius, tx + self.radius, ty + self.radius}
end


function BindingStone.grid()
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


function BindingStone:pointTile(point)
    local tx, ty = self:tilePos()
    return tx + point.dx, ty + point.dy
end


function BindingStone:pointNear(tx, ty)
    -- The point at a tile or right beside it, nil for none
    for i, point in ipairs(self.points) do
        local px, py = self:pointTile(point)
        if math.abs(px - tx) <= 1 and math.abs(py - ty) <= 1 then
            return i
        end
    end
    return nil
end


function BindingStone:groundAt(tx, ty)
    -- Where a body stands that is put in that tile: there or on the floor under it, nil when there is none near
    -- Joined computers have no survey, so this looks at the map alone
    self.ground = self.ground or Pathfinder.new(BindingStone.grid(), HELPER_BODY)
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


function BindingStone:mark(tx, ty)
    -- A click on a tile while its points are set: takes the point there away, else adds one after the last
    -- Returns false and why when it cant
    local x, y = self:groundAt(tx, ty)
    local near = self:pointNear(tx, ty) or (x ~= nil and self:pointNear(x, y) or nil)
    if near ~= nil then
        table.remove(self.points, near)
        return true
    end
    if #self.points >= HELPER_POINTS then
        return false, "It remembers " .. HELPER_POINTS .. " points, click one to take it away"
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


function BindingStone:findHome()
    -- Where its helper stands at home: the nearest place to stand to the stone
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


function BindingStone:plan(dt)
    -- Learns its area. The last finished survey is used until the new one is done
    if self.finder == nil then
        self.finder = Pathfinder.new(BindingStone.grid(), HELPER_BODY)
        self.stale = 0
        map.watchers[self] = function(x, y)
            local tx, ty = map:mapToTile(x, y)
            local cx, cy = self:tilePos()
            local near = self.radius + LIFT_HEIGHT + 2
            if math.abs(tx - cx) <= near and math.abs(ty - cy) <= near then
                self.finder:changed(tx, ty)
                self.stale = HELPER_LEARN_DELAY     -- Building a wall is many blocks, not a new survey for each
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
    if self.surveying ~= nil and self.surveying:step(HELPER_SURVEY_NODES) then
        self.survey, self.surveying = self.surveying, nil
    end
end


function BindingStone:master()
    -- The player it is bound to, nil while they arent in the world
    for i, player in ipairs(Players.all) do
        if player.name == self.boundTo then
            return player
        end
    end
    return nil
end


function BindingStone.levelFor(player)
    return math.max(1, math.floor((player.level or 1) * HELPER_LEVEL_SHARE + 0.5))
end


function BindingStone:canWear(slot, stack)
    -- Armor and what the hands hold, trinkets stay with players
    if stack == nil or not Equipments.fits(slot, stack, self.equipment) then
        return false, "That doesnt go there"
    end
    return true
end


function BindingStone:canTeach(spell, level)
    -- Whether its helper can learn a spell, or false and why
    if spell.core == "Self" or spell.core == "Block" then
        return false, "It cant cast " .. spell.core .. " spells"
    end
    local complexity = spell:getParams().complexity
    local most = ENTITY_REGISTRY.Helper.statsAt(level or self.level, self.equipment).maxComplexity
    if complexity > most then
        return false, string.format("Too complex: %d, it takes up to %d", complexity, most)
    end
    return true
end


function BindingStone:teach(name, spell)
    -- A copy, the owner's own spell can change without it. When it knows as many as it can, the last one makes room
    while #self.spells >= HELPER_SPELLS do
        table.remove(self.spells)
    end
    table.insert(self.spells, {name = name, spell = Spell.fromData(spell:toData())})
    self:changed()
end


function BindingStone:forget(index)
    table.remove(self.spells, index)
    self:changed()
end


function BindingStone:changed()
    -- Its helper takes on what it holds now
    if self.helper ~= nil and not self.helper.dying then
        self.helper:learn(self.level, self.equipment, self.spells, self:does("guard"))
    end
end


function BindingStone:hasOrder(order)
    -- True while it still has an order like that(its screen changes them, and a joined player's makes them anew)
    for i, each in ipairs(self.orders) do
        if Orders.same(each, order) then
            return true
        end
    end
    return false
end


function BindingStone:guards()
    for i, entry in ipairs(self.spells) do
        if ENTITY_REGISTRY.Helper.fights(entry.spell) then
            return true
        end
    end
    return false
end


function BindingStone:farms(kind)
    -- Whether it was taught a spell with Grow or Harvest(kind "grow" or "harvest", either without one)
    for i, entry in ipairs(self.spells) do
        local params = entry.spell:getParams()
        if (kind ~= "harvest" and params.grow > 0) or (kind ~= "grow" and params.harvest > 0) then
            return true
        end
    end
    return false
end


function BindingStone:feed(dt)
    -- Its owner's mana network fills its helper's mana, when a node is in reach of the stone
    local mana = self.helper.manaBar
    local x, y = self.x + self.width / 2, self.y + self.height / 2
    if mana.currentMana >= mana.maxMana then
        return
    end
    local node = self:network()
    if node == nil then
        return
    end
    local got = ManaNetwork.take(node, math.min(HELPER_MANA_FILL * dt, mana.maxMana - mana.currentMana))
    mana.currentMana = mana.currentMana + got
    self.beamIn = (self.beamIn or 0) - dt
    if got > 0 and self.beamIn <= 0 then
        self.beamIn = 0.5
        ManaNetwork.flow(node, x, y)
    end
end


function BindingStone:network()
    -- The node its helper is kept and filled from: near the stone, in its owner's network. nil for none
    local node = ManaNetwork.nodeNear(self.x + self.width / 2, self.y + self.height / 2)
    if node ~= nil and self.boundTo and ManaNetwork.ownedBy(node, {name = self.boundTo}) then
        return node
    end
    return nil
end


function BindingStone:isFree(dt)
    -- One helper of every owner needs no upkeep: the stone that had that before, or the first one there
    -- Also true for a moment while it isnt known which one that is
    if not self.boundTo then
        return true
    end
    local first = map.freeHelpers[self.boundTo]
    if first == nil or first.boundTo ~= self.boundTo or map:peek(first.mx, first.my) ~= first then
        self.freeIn = (self.free and 0 or self.freeIn or FREE_WAIT) - dt
        if self.freeIn > 0 then
            return true
        end
        first, self.freeIn = self, nil
        map.freeHelpers[self.boundTo] = self
    end
    self.free = first == self
    return self.free
end


function BindingStone:keep(dt)
    -- Pays its helper's upkeep once a second, returns whether it can stay
    if self:isFree(dt) then
        self.resting = false
        return true
    end
    self.upkeepIn = (self.upkeepIn or 0) - dt
    if self.upkeepIn > 0 then
        return not self.resting
    end
    self.upkeepIn = 1
    local node = self:network()
    if node ~= nil and ManaNetwork.stored(node) >= HELPER_UPKEEP * (self.resting and HELPER_WAKE or 1) then
        ManaNetwork.take(node, HELPER_UPKEEP)
        self.resting = false
    elseif not self.resting then
        self.resting = true
        require("world_utils.popups").add("Needs mana", self.x + self.width / 2, self.y, HELPER_COLOR)
    end
    return not self.resting
end


function BindingStone:update(dt)
    self:plan(dt)
    local owner = self:master()
    if owner ~= nil and BindingStone.levelFor(owner) ~= self.level then
        self.level = BindingStone.levelFor(owner)
        self:changed()
    end
    if self.helper ~= nil and self.helper.body:isDestroyed() then
        self.helper = nil
        self.reform = HELPER_REFORM
        require("world_utils.popups").add("Back in " .. HELPER_REFORM .. " s", self.x + self.width / 2, self.y, HELPER_COLOR)
    end
    if self.reform ~= nil then
        self.reform = self.reform - dt
        if self.reform > 0 then
            return
        end
        self.reform = nil
    end
    if not self:keep(dt) then
        if self.helper ~= nil then
            self.helper:destroy()
            self.helper = nil
        end
        return
    end
    if self.helper == nil and self.home ~= nil then
        local x, feet = (self.home.tx + 0.5) * TILE_SIZE, (self.home.ty + 1) * TILE_SIZE
        self.helper = ENTITY_REGISTRY.Helper:new(x, feet - PLAYER_HEIGHT / 2)
        self.helper.stone = self
        map.helpers:add(self.helper)
        self:changed()
    end
    if self.helper ~= nil then
        self.helper.owner = owner       -- Its kills are theirs(see Entity:killer)
        self:feed(dt)
        self.helper:update(dt)
    end
end


function BindingStone:release()
    -- The stone is gone or its chunk is put away, so is its helper(see Helpers:update)
    if self.helper ~= nil then
        self.helper:destroy()
        self.helper = nil
    end
    map.watchers[self] = nil
    self.finder, self.home, self.survey, self.surveying = nil, nil, nil, nil
end


function BindingStone:mayUse(who)
    -- Only its owner gives its helper orders
    return not self.boundTo or who == nil or who.name == self.boundTo
end


function BindingStone:interact(who)
    who = who or Players.localPlayer
    if not self:mayUse(who) then
        require("world_utils.popups").add("Bound to " .. self.boundTo, self.x + self.width / 2, self.y, BLOCK_COLOR)
        return
    end
    uihandler:openStation(self)
end


function BindingStone:pickUp(who)
    if not self:mayUse(who) then
        require("world_utils.popups").add("Bound to " .. self.boundTo, self.x + self.width / 2, self.y, BLOCK_COLOR)
        return false
    end
    if not self:hasContents() then
        -- What its helper carries comes along
        for i, slot in ipairs(self.carried.slots) do
            if slot then
                local left = Inventories.addStack(who.inventory, slot)
                if left > 0 then
                    map.drops:spawn(slot.item, left, self.x + self.width / 2, self.y)
                end
                self.carried.slots[i] = false
            end
        end
    end
    return Block.pickUp(self, who)
end


function BindingStone:hasContents()
    -- The gear, so it isnt lost with the stone. The spells are only copies
    for slot, stack in pairs(self.equipment) do
        if stack then
            return true
        end
    end
    return false
end


function BindingStone:damage(dmg, power, source)
    if not self:hasContents() and Inventories.isEmpty(self.carried) then
        Block.damage(self, dmg, power, source)
    end
end


function BindingStone:placed(who)
    self.boundTo = who.name
    self.level = BindingStone.levelFor(who)
end


function BindingStone:tooltip()
    return Items.displayName(self.name) .. (self.boundTo and "\nBound to " .. self.boundTo or "")
        .. (self.resting and "\nIts helper needs mana" or "") .. "\n" .. Block.pickUpHint()
end


local function savedPoints(data, range)
    -- Its points as plain data, broken ones left out
    local points = {}
    for i, point in ipairs(type(data) == "table" and data or {}) do
        local dx, dy = type(point) == "table" and tonumber(point.dx), type(point) == "table" and tonumber(point.dy)
        if dx and dy and math.abs(dx) <= range and math.abs(dy) <= range and #points < HELPER_POINTS then
            table.insert(points, {dx = math.floor(dx), dy = math.floor(dy)})
        end
    end
    return points
end


local function ownJobs(jobs)
    -- Whether they arent as a new stone has them
    for i, job in ipairs(jobs) do
        if not job.on or job.kind ~= HELPER_JOBS[i] then
            return true
        end
    end
    return false
end


function BindingStone:hasOwnState()
    return Block.hasOwnState(self) or self.boundTo ~= false or self.radius ~= math.min(HELPER_RADIUS, self.info.range)
        or #self.spells > 0 or #self.points > 0 or #self.orders > 0 or self.harvestTo ~= false or ownJobs(self.jobs) or self:hasContents() or not Inventories.isEmpty(self.carried)
end


function BindingStone:saveData()
    -- Its setting, its owner and what it was given, its helper is made again at home
    local spells = {}
    for i, entry in ipairs(self.spells) do
        spells[i] = {name = entry.name, spell = entry.spell:toData()}
    end
    return {
        name = self.name, x = self.x, y = self.y, width = self.width, height = self.height,
        hpBar = {currentHP = self.hpBar.currentHP, maxHP = self.hpBar.maxHP, regen = 0},
        radius = self.radius, boundTo = self.boundTo, level = self.level, free = self.free, resting = self.resting, points = savedPoints(self.points, self.info.range),
        spells = spells, equipment = Equipments.toData(self.equipment), orders = Orders.toData(self.orders),
        harvestTo = self.harvestTo, jobs = BindingStone.newJobs(self.jobs),
        carried = Inventories.toData(self.carried),
    }
end


function BindingStone:load(data)
    Block.load(self, data)
    local radius = math.floor(tonumber(data.radius) or HELPER_RADIUS)
    self:setRadius(radius)
    self.boundTo = type(data.boundTo) == "string" and data.boundTo or false
    self.free, self.resting = data.free == true, data.resting == true
    self.level = math.max(1, math.min(MAX_LEVEL, math.floor(tonumber(data.level) or 1)))
    self.equipment = Equipments.fromData(type(data.equipment) == "table" and data.equipment or {})
    self.orders = Orders.fromData(data.orders, self.info.orders)
    self.jobs = BindingStone.newJobs(data.jobs)
    self.points = savedPoints(data.points, self.info.range)
    local to = type(data.harvestTo) == "table" and data.harvestTo or {}
    self.harvestTo = tonumber(to.x) and tonumber(to.y) and {x = tonumber(to.x), y = tonumber(to.y)} or false
    self.carried = Inventories.fromData(data.carried, self.info.carry)
    self.spells = {}
    for i, entry in ipairs(type(data.spells) == "table" and data.spells or {}) do
        if i <= HELPER_SPELLS and type(entry) == "table" and type(entry.spell) == "table" then
            local ok, spell = pcall(Spell.fromData, entry.spell)
            if ok and spell.core ~= "Self" and spell.core ~= "Block" then
                table.insert(self.spells, {name = tostring(entry.name or "Spell"), spell = spell})
            end
        end
    end
    self:changed()
end


function BindingStone:setRadius(radius)
    radius = math.max(HELPER_MIN_RADIUS, math.min(self.info.range, radius))
    if radius ~= self.radius then
        self.radius = radius
        self.stale = self.finder ~= nil and 0 or self.stale
    end
end


-- One block class per stone, they only differ in their info table
for i, info in ipairs(STONES) do
    local class = BindingStone:new()
    class.info = info
    class.recipes = info.recipes
    class.light = info.light
    class.tooltipLines = function()
        return {{text = "Its helper goes " .. info.range .. " tiles away,"}, {text = "takes " .. info.orders .. " crafting orders"},
            {text = "and carries " .. info.carry .. " stacks"}}
    end
    registerBlock(info.name, class)
end

return BindingStone
