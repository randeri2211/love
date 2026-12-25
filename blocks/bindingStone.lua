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
-- Its helper lives while the stone runs: near a player or in a running chunk(see world_utils/simulation), like a turret
-- It also keeps what its owner gave the helper: up to HELPER_SPELLS spells from their spellbook, and gear. When the
-- helper falls the stone makes it again after HELPER_REFORM seconds, with all of it
-- orders are what it makes(see items/orders and entities/helperWork), carried is what it has in its hands
local BindingStone = Block:new()
Block.asBackground(BindingStone)
BindingStone.recipes = {{station = "Forge", tier = 3, category = "Magic", inputs = {{item = "Stone", count = 10},
    {item = "IronBar", count = 4}, {item = "ArcaneDust", count = 4}}}}
BindingStone.netVolatile = {boundTo = true, level = true, carried = true}   -- A screen never changes these(see network/screenSync)
BindingStone.panel = "ui.bindingPanel"      -- What interacting opens(see CharacterScreen:blockPanel)

local AROUND = 3        -- Tiles from the stone its helper's first place to stand is looked for


function BindingStone:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "BindingStone"
    block.tile = "bindingStone"
    block.hpBar = HPBar(25, 25, 0)
    block.radius = HELPER_RADIUS
    block.boundTo = false       -- The name of the player it belongs to
    block.level = 1             -- Its helper's, from its owner's when they were last here
    block.spells = {}           -- What it was taught: {name, spell} each
    block.equipment = Equipment()
    block.orders = {}
    block.carried = Inventory(HELPER_CARRY)

    return block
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
    if #self.spells >= HELPER_SPELLS then
        return false, "It knows " .. HELPER_SPELLS .. " spells, forget one first"
    end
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
    -- A copy, the owner's own spell can change without it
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
        self.helper:learn(self.level, self.equipment, self.spells)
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


function BindingStone:feed(dt)
    -- Its owner's mana network fills its helper's mana, when a node is in reach of the stone
    local mana = self.helper.manaBar
    local x, y = self.x + self.width / 2, self.y + self.height / 2
    if mana.currentMana >= mana.maxMana then
        return
    end
    local node = ManaNetwork.nodeNear(x, y)
    if node == nil or not self.boundTo or not ManaNetwork.ownedBy(node, {name = self.boundTo}) then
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
    return Items.displayName(self.name) .. (self.boundTo and "\nBound to " .. self.boundTo or "") .. "\n" .. Block.pickUpHint()
end


function BindingStone:hasOwnState()
    return Block.hasOwnState(self) or self.boundTo ~= false or self.radius ~= HELPER_RADIUS
        or #self.spells > 0 or #self.orders > 0 or self:hasContents() or not Inventories.isEmpty(self.carried)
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
        radius = self.radius, boundTo = self.boundTo, level = self.level,
        spells = spells, equipment = Equipments.toData(self.equipment), orders = Orders.toData(self.orders),
        carried = Inventories.toData(self.carried),
    }
end


function BindingStone:load(data)
    Block.load(self, data)
    local radius = math.floor(tonumber(data.radius) or HELPER_RADIUS)
    self:setRadius(radius)
    self.boundTo = type(data.boundTo) == "string" and data.boundTo or false
    self.level = math.max(1, math.min(MAX_LEVEL, math.floor(tonumber(data.level) or 1)))
    self.equipment = Equipments.fromData(type(data.equipment) == "table" and data.equipment or {})
    self.orders = Orders.fromData(data.orders)
    self.carried = Inventories.fromData(data.carried, HELPER_CARRY)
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
    radius = math.max(HELPER_MIN_RADIUS, math.min(HELPER_MAX_RADIUS, radius))
    if radius ~= self.radius then
        self.radius = radius
        self.stale = self.finder ~= nil and 0 or self.stale
    end
end


registerBlock("BindingStone", BindingStone)

return BindingStone
