local Block = require "blocks.block"
local BigBlock = require "blocks.bigBlock"
local HPBar = require "components.hpBar"
local ManaShader = require "world_utils.manaShader"
local ManaNetwork = require "world_utils.manaNetwork"
local Players = require "entities.players"
local AutomatonCore = require "entities.automatonCore"

-- The Mana Controller(see docs/game-design: Mana network): the heart of a player's mana network, which does nothing without it
-- (see ManaNetwork.isOn). Every player has one at most. It is a node that holds some mana itself
-- Its slots take Automaton Cores(cores, false for an empty one, see entities/automatonCore), more of them open with its
-- owner's level(see openSlots). They work wherever their spot is, so it runs however far away its owner is
-- Interacting opens its screen(see ui/controllerPanel), for its owner alone. It cant be picked up with cores inside
local ManaController = BigBlock:new()
ManaController.displayName = "Mana Controller"
ManaController.panel = "ui.controllerPanel"     -- What interacting opens(see CharacterScreen:blockPanel)
ManaController.footprint = {2, 2}
Block.asBackground(ManaController)
ManaController.art = "manaController"
ManaController.manaNode = true          -- Part of a mana network(see world_utils/manaNetwork)
ManaController.networkController = true
ManaController.capacity = MANA_CONTROLLER_CAPACITY
ManaController.runsAnywhere = true      -- See world_utils/simulation
-- What the host tells everyone as it changes(see network/liveSync), and what a screen never changes(see network/screenSync)
ManaController.netLive = {"mana", "networkOn", "gainRate", "spendRate", "ownerLevel", "restingSlots"}
ManaController.netVolatile = {mana = true, networkOn = true, ownerLevel = true, networkOwner = true, work = true}

-- In its 64 x 64 picture(see tools/partart/controllerArt.py): the glass, and a light for every slot
local WINDOW = {22, 16, 20, 24}
local LIGHTS = {{10, 18}, {10, 28}, {10, 38}, {50, 18}, {50, 28}, {50, 38}}
local LIGHT = 4


function ManaController:new(x, y, width, height)
    local block = BigBlock.new(self, x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "ManaController"
    block.hpBar = HPBar(MANA_BATTERY_HP, MANA_BATTERY_HP, 0)
    block.mana = 0
    block.feedPlayer = false    -- Pays the player's spells like a battery
    block.ownerLevel = 1        -- When they were last here
    block.gainRate, block.spendRate = 0, 0      -- Mana a second into and out of its network
    block.restingSlots = ""     -- The slots whose automaton is called back for mana, as "2 3"
    block.cores = {}
    for i = 1, MANA_CONTROLLER_SLOTS do
        block.cores[i] = false
    end

    return block
end


function ManaController.slotLevel(index)
    -- The level a slot opens at
    return (index - 1) * MANA_CONTROLLER_SLOT_LEVELS
end


function ManaController:isOpen(index)
    return self.ownerLevel >= ManaController.slotLevel(index)
end


function ManaController:firstCore()
    for i, core in ipairs(self.cores) do
        if core then
            return core
        end
    end
    return nil
end


function ManaController:putIn(index, name)
    -- An Automaton Core by item name into an empty slot, returns it
    local core = AutomatonCore.new(name, self, index)
    core:setLevel(AutomatonCore.levelFor({level = self.ownerLevel}))
    self.cores[index] = core
    return core
end


function ManaController:takeOut(index)
    -- Its automaton goes, and lets go of what it carried
    local core = self.cores[index]
    core:release()
    local x, y = self:box()
    for i, slot in ipairs(core.carried.slots) do
        if slot then
            map.drops:spawn(slot.item, slot.count, x + TILE_SIZE, y + TILE_SIZE)
            core.carried.slots[i] = false
        end
    end
    self.cores[index] = false
end


function ManaController:isResting(index)
    -- Called back for mana. Joined computers know it from the host's word
    return (" " .. self.restingSlots .. " "):find(" " .. index .. " ", 1, true) ~= nil
end


function ManaController:update(dt)
    local Simulation = require "world_utils.simulation"
    for i, player in ipairs(Players.all) do
        if player.name == self.networkOwner then
            self.ownerLevel = player.level or 1
        end
    end
    local resting = {}
    for i, core in ipairs(self.cores) do
        if core then
            core:setLevel(AutomatonCore.levelFor({level = self.ownerLevel}))
            if Simulation.runsAt(core.mx, core.my) then
                core:update(dt)
            end
            if core.resting then
                table.insert(resting, i)
            end
        end
    end
    self.restingSlots = table.concat(resting, " ")
end


function ManaController:fillAmount()
    return self.mana / self.capacity
end


function ManaController:beamPoint()
    -- Where network beams leave it: the top of its glass
    local x, y, w, h = self:box()
    return x + w / 2, y + (WINDOW[2] + 4) / 64 * h
end


function ManaController:mayUse(who)
    return self.networkOwner == nil or who == nil or who.name == self.networkOwner
end


function ManaController:refuses(who)
    -- Tells a player it isnt theirs, true when it did
    if self:mayUse(who) then
        return false
    end
    require("world_utils.popups").add(self.networkOwner .. "'s Mana Controller", self.x + TILE_SIZE, self.y - TILE_SIZE, BLOCK_COLOR)
    return true
end


function ManaController:interact(who)
    if not self:refuses(who or Players.localPlayer) then
        uihandler:openStation(self)
    end
end


function ManaController:pickUp(who)
    return not self:refuses(who) and Block.pickUp(self, who)
end


function ManaController:hasContents()
    return self:firstCore() ~= nil
end


function ManaController:damage(dmg, power, source)
    if not self:hasContents() then
        Block.damage(self, dmg, power, source)
    end
end


function ManaController.placeProblem(mx, my, class, player)
    -- One for every player, a second one would be a second network
    if player ~= nil and ManaNetwork.controllerOf(player.name) ~= nil then
        return "You have a Mana Controller already"
    end
    return nil
end


function ManaController:placed(who)
    self.networkOwner = who.name
    self.ownerLevel = who.level or 1
end


function ManaController:tooltip()
    local count = 0
    for i, core in ipairs(self.cores) do
        count = count + (core and 1 or 0)
    end
    return string.format("Mana Controller%s\n%d / %d mana\n%d automaton%s\n%s", self.networkOwner and "\nOf " .. self.networkOwner or "",
        math.floor(self.mana), self.capacity, count, count == 1 and "" or "s", Block.pickUpHint())
end


local function glow(x, y, size, fill, cores)
    -- The mana behind its glass, and the lights of the slots that hold a core
    local s = size / 64
    ManaShader.fill(x + WINDOW[1] * s, y + WINDOW[2] * s, WINDOW[3] * s, WINDOW[4] * s, fill)
    for i, light in ipairs(LIGHTS) do
        if cores[i] then
            love.graphics.setColor(AUTOMATON_COLOR)
            love.graphics.rectangle("fill", x + light[1] * s, y + light[2] * s, LIGHT * s, LIGHT * s)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end


function ManaController:drawGlow()
    -- After the light(see Map:drawGlow)
    local x, y, w = self:box()
    glow(x, y, w, self:fillAmount(), self.cores)
end


function ManaController:drawIcon(x, y, size)
    BigBlock.drawIcon(self, x, y, size)
    glow(x, y, size, 0.6, {true, false, false, true})
end


function ManaController:hasOwnState()
    return BigBlock.hasOwnState(self) or self.mana > 0 or self.feedPlayer or self:hasContents()
end


function ManaController:saveData()
    -- cores is what its screen changes, work what they do on their own
    local cores, work = {}, {}
    for i, core in ipairs(self.cores) do
        cores[i] = core and core:saveData() or false
        work[i] = core and core:workData() or false
    end
    return {
        name = self.name, x = self.x, y = self.y, width = self.width, height = self.height,
        hpBar = {currentHP = self.hpBar.currentHP, maxHP = self.hpBar.maxHP, regen = 0}, networkOwner = self.networkOwner,
        mana = self.mana, feedPlayer = self.feedPlayer, ownerLevel = self.ownerLevel, cores = cores, work = work,
    }
end


function ManaController:load(data)
    -- From a save, or what a joined player's screen made of it: cores that stay keep their automaton at work
    BigBlock.load(self, data)
    self.mana = math.max(0, math.min(self.capacity, tonumber(data.mana) or 0))
    self.feedPlayer = data.feedPlayer == true
    self.ownerLevel = math.max(1, math.min(MAX_LEVEL, math.floor(tonumber(data.ownerLevel) or 1)))
    local cores, work = type(data.cores) == "table" and data.cores or {}, type(data.work) == "table" and data.work or {}
    for i = 1, MANA_CONTROLLER_SLOTS do
        local saved = type(cores[i]) == "table" and cores[i] or nil
        local item = saved ~= nil and ITEM_REGISTRY[saved.name] or nil
        if item == nil or item.automatonCore == nil then
            saved = nil
        end
        if self.cores[i] and (saved == nil or self.cores[i].name ~= saved.name) then
            self:takeOut(i)
        end
        if saved ~= nil then
            local core = self.cores[i] or self:putIn(i, saved.name)
            core:load(saved)
            if type(work[i]) == "table" and work[i].name == core.name then
                core:loadWork(work[i])
            end
        end
    end
end


ManaController.recipes = {{station = "Forge", tier = 2, category = "Mana",
    inputs = {{item = "Stone", count = 20}, {item = "CopperBar", count = 6}, {item = "ArcaneDust", count = 4}}}}
registerBlock("ManaController", ManaController)

return ManaController
