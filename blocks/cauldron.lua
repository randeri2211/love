local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Potions = require "items.potions"
local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- Where potions are brewed(see docs/game-design: Alchemy): its screen(ui/cauldronPanel) takes what they are made from, and
-- a player's or a brewing automaton's(see jobs/brewing) spell that touches it finishes the brew(tend, spells reach it like crops, see magic/tending). What is in it says
-- which potion, the runes in the spell say which version and how many bottles(see Potions.version)
-- One cast brews once, a held laser or many bullets go on once every CAULDRON_REST seconds while there is enough in it
local Cauldron = Block:new()
Block.asBackground(Cauldron)
Cauldron.tendable = true
Cauldron.workplace = true        -- Automatons make things at it(see Orders.places)
Cauldron.panel = "ui.cauldronPanel"      -- What interacting opens(see CharacterScreen:blockPanel)
Cauldron.recipes = {{station = "Forge", tier = 2, category = "Stations",
    inputs = {{item = "CopperBar", count = 6}, {item = "Stone", count = 10}}}}
Cauldron.netLive = {"shown", "brews"}       -- How it looks, the host tells everyone(see network/liveSync)
Cauldron.netVolatile = {shown = true, brews = true}

local SLOTS = 3         -- For what goes in
local WATER = {0.3, 0.45, 0.6}
local SURFACE = {8 / 32, 9 / 32, 16 / 32, 3 / 32}       -- The liquid in its picture: x, y, w, h of the tile
local PUFF = 0.9        -- Seconds the steam of a finished brew rises


function Cauldron:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Cauldron"
    block.tile = "cauldron"
    block.hpBar = HPBar(15, 15, 0)
    block.inputs = {}
    for i = 1, SLOTS do
        block.inputs[i] = false
    end
    block.output = false
    block.restUntil = 0     -- On the world's clock
    block.shown = ""        -- The potion whose color it has, "" for water
    block.brews = 0         -- Counts up with every brew, for the steam

    return block
end


function Cauldron:problem(name, count)
    -- Why nothing can be brewed now, nil when it can. With a name and count: whether that fits in its output
    if self:brew() == nil then
        for i, stack in ipairs(self.inputs) do
            if stack then
                return "These dont make a potion"
            end
        end
        return "It is empty"
    end
    local out = self.output
    if out and (name ~= nil and out.item ~= name or out.count + (count or 1) > Items.maxStack(out.item)) then
        return "Take the potions out first"
    end
    return nil
end


function Cauldron:brew()
    return Potions.match(self.inputs)
end


function Cauldron:wants(tends)
    -- Whether that spell brews something, others fly past
    if tends.brew == nil or (map.time or 0) < self.restUntil or self:brew() == nil then
        return false
    end
    return self:problem(Potions.brewed(self:brew(), tends.brew)) == nil
end


function Cauldron:tend(tends)
    if tends.brew == nil or (map.time or 0) < self.restUntil then
        return
    end
    local kind = self:brew()
    local name, count = nil, nil
    if kind ~= nil then
        name, count = Potions.brewed(kind, tends.brew)
    end
    local x, y = self.x + self.width / 2, self.y
    local problem = self:problem(name, count)
    if problem ~= nil then
        if self:hasContents() then      -- An empty one says nothing, fights happen around it
            self.restUntil = (map.time or 0) + CAULDRON_REST
            Popups.add(problem, x, y, BLOCK_COLOR)
        end
        return
    end
    for i, input in ipairs(kind.inputs) do
        local need = input.count
        for j, stack in ipairs(self.inputs) do
            if stack and stack.item == input.item then
                local taken = math.min(need, stack.count)
                need, stack.count = need - taken, stack.count - taken
                self.inputs[j] = stack.count > 0 and stack or false
            end
        end
    end
    self.output = {item = name, count = (self.output and self.output.count or 0) + count}
    self.restUntil = (map.time or 0) + CAULDRON_REST
    self.brews = self.brews + 1
    self:look()
    Popups.add("+" .. count .. " " .. Items.displayName(name), x, y, kind.tint)
    Sound.at("steam", x, y)
    map:blockChanged(self.mx, self.my)
end


function Cauldron:look()
    local kind = self:brew()
    self.shown = kind and kind.name or self.output and ITEM_REGISTRY[self.output.item].potion and ITEM_REGISTRY[self.output.item].potion.kind or ""
end


function Cauldron:update(dt)
    -- Its slots change in a screen, here or a joined player's
    self:look()
end


function Cauldron:interact()
    uihandler:openStation(self)
end


function Cauldron:tooltip()
    local kind = Potions.KINDS[self.shown]
    return Items.displayName(self.name) .. "\n" .. (self:brew() and "Cast a spell at it: " .. self:brew().title
        or kind and kind.title or "Empty") .. "\n" .. INTERACT_KEY:upper() .. " to open\n" .. Block.pickUpHint()
end


function Cauldron:hasContents()
    for i, stack in ipairs(self.inputs) do
        if stack then
            return true
        end
    end
    return self.output ~= false
end


function Cauldron:damage(dmg, power, source)
    -- It holds together while anything is in it
    if not self:hasContents() then
        Block.damage(self, dmg, power, source)
    end
end


function Cauldron:hasOwnState()
    return Block.hasOwnState(self) or self:hasContents()
end


function Cauldron:saveData()
    return {
        name = self.name, x = self.x, y = self.y, width = self.width, height = self.height,
        hpBar = {currentHP = self.hpBar.currentHP, maxHP = self.hpBar.maxHP, regen = 0},
        inputs = self.inputs, output = self.output,
    }
end


function Cauldron:load(data)
    Block.load(self, data)
    self.inputs = {}
    for i = 1, SLOTS do
        self.inputs[i] = Inventories.stackFromData(type(data.inputs) == "table" and data.inputs[i])
    end
    self.output = Inventories.stackFromData(data.output)
    self:look()
end


function Cauldron:draw()
    -- The liquid has the color of what is in it and moves, so it isnt in the sprite batch
    Block.draw(self)
    local kind = Potions.KINDS[self.shown]
    local c, now = kind and kind.tint or WATER, love.timer.getTime()
    local px = self.width / 32
    local x, y, w, h = self.x + SURFACE[1] * self.width, self.y + SURFACE[2] * self.height, SURFACE[3] * self.width, SURFACE[4] * self.height
    love.graphics.setColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(math.min(1, c[1] * 1.2), math.min(1, c[2] * 1.2), math.min(1, c[3] * 1.2))
    love.graphics.rectangle("fill", x, y, w, px)
    if kind ~= nil then
        for i = 0, 2 do         -- Bubbles
            local t = (now * 0.7 + i * 0.37 + self.mx * 0.13) % 1
            local bx = x + math.floor(((i * 5 + 2 + math.floor(now * 0.7 + i * 0.37 + self.mx * 0.13) * 3) % 14)) * px
            love.graphics.setColor(math.min(1, c[1] + 0.25), math.min(1, c[2] + 0.25), math.min(1, c[3] + 0.25), 1 - t)
            love.graphics.rectangle("fill", bx, y - math.floor(t * 5) * px, 2 * px, 2 * px)
        end
    end
    if self.seenBrews ~= nil and self.brews > self.seenBrews then
        self.puffAt = now
    end
    self.seenBrews = self.brews
    local since = now - (self.puffAt or -PUFF)
    if since < PUFF then
        for i = 0, 5 do
            local t = since / PUFF
            love.graphics.setColor(0.5 + c[1] / 2, 0.5 + c[2] / 2, 0.5 + c[3] / 2, 0.7 * (1 - t))
            local size = (3 + i % 3 + math.floor(t * 4)) * px
            love.graphics.rectangle("fill", x + (i * 7 % 14) * px + math.floor(math.sin(i * 2 + t * 4) * 3) * px, y - math.floor(t * (18 + i * 3)) * px - size, size, size)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end


registerBlock("Cauldron", Cauldron)

return Cauldron
