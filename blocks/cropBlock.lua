local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Items = require "items.items"
local Players = require "entities.players"
local Inventories = require "items.inventories"
local Sound = require "world_utils.sound"
local Popups = require "world_utils.popups"

-- Crops(see docs/game-design: Farming): planted from seeds on soil(a block with soil), they grow in CROP_STAGES stages
-- and then wait to be picked. Walked through like a plant, spells pass through them too and never hurt them
-- How grown one is comes from the world's clock: grown is the seconds of growth it had at the time at, so a field grows
-- while its chunk is away and nothing runs for it
-- Magic changes them(see magic/tending): Grow quickens one for a while, Harvest picks a ripe one and plants it again,
-- an element makes a growing one something else(changes)
local CropBlock = Block:new()
CropBlock.sound = "Dirt"
Block.asBackground(CropBlock)       -- Shift and the interact key take it out again
CropBlock.noItem = true             -- Its seeds are what is carried(see items/farming)
CropBlock.isCrop = true
CropBlock.tendable = true         -- Spells do something to it(see magic/tending), trees are too(see blocks/floraBlock)
CropBlock.needsSupport = true
CropBlock.replaceable = false

CROP_REGISTRY = {}


function registerCrop(name, crop, base)
    -- crop is {seeds = the seeds' item, gives = what it is picked for, count = {least, most}, time = seconds to ripen,
    -- tile = its tiles' name(tile1 up to tileCROP_STAGES, and tileFruit drawn over the last in the color of what it gives),
    -- wild = {plant = chance}: the wild plants its seeds are found in(see blocks/floraBlock),
    -- changes = {element = what it gives instead}, block = its block's name(name .. "Crop"), title = what its tooltip says,
    -- icon = its seeds' own, soil = {block = true} it grows on besides what every crop does, soilText = all of that in words}
    -- The items are made in items/farming. base is its block class, a CropBlock when left out(trees: blocks/saplingBlock)
    crop.name = name
    CROP_REGISTRY[name] = crop
    crop.block = crop.block or name .. "Crop"
    local class = (base or CropBlock):new()
    class.crop = crop
    registerBlock(crop.block, class)
end


function CropBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.crop.block
    block.tile = self.crop.tile .. CROP_STAGES
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge
    block.grown, block.at = 0, map ~= nil and map.time or 0
    block.quick, block.quickUntil = 1, 0       -- How many times as fast it grows, until when
    block.changed = false                      -- The element that changed it

    return block
end


-- Growing
function CropBlock:growth()
    -- Seconds of growth it has now
    local now = map.time or 0
    local quick = math.max(0, math.min(now, self.quickUntil) - self.at)
    return self.grown + math.max(0, now - self.at) + quick * (self.quick - 1)
end


function CropBlock:isRipe()
    return self:growth() >= self.crop.time
end


function CropBlock:stage()
    return math.min(CROP_STAGES, 1 + math.floor(self:growth() / self.crop.time * (CROP_STAGES - 1)))
end


function CropBlock:quickLeft()
    -- Seconds it is still quickened for
    return math.max(0, self.quickUntil - (map.time or 0))
end


function CropBlock:timeLeft()
    -- Seconds until it is ripe
    local need = self.crop.time - self:growth()
    local fast = self:quickLeft()
    if need <= fast * self.quick then
        return math.max(0, need / self.quick)
    end
    return need - fast * (self.quick - 1)
end


function CropBlock:quicken(speed)
    self.grown, self.at = self:growth(), map.time or 0
    self.quick, self.quickUntil = speed, self.at + CROP_QUICK_TIME
    map:blockChanged(self.mx, self.my)
end


function CropBlock:produce()
    -- What it is picked for now
    return self.changed and self.crop.changes[self.changed] or self.crop.gives
end


-- Magic
function CropBlock:elementFor(tends)
    -- The element that would change it, of the ones a spell has. The first it has a change for: with two elements it
    -- would go back and forth between them
    for i, element in ipairs(tends.elements or {}) do
        if self.crop.changes ~= nil and self.crop.changes[element] ~= nil then
            return element ~= self.changed and element or nil
        end
    end
    return nil
end


function CropBlock:wants(tends)
    -- Whether Grow or Harvest does anything for it now, a spell flies past the ones that dont need it
    if self:isRipe() then
        return tends.harvest > 0
    end
    if tends.grow <= 0 then
        return false
    end
    return self:quickLeft() < CROP_QUICK_TIME / 2 or 1 + CROP_QUICK * tends.grow > self.quick + 0.01
end


function CropBlock:tend(tends, who)
    -- A spell touched it(see magic/tending). who cast it, an automaton keeps what it harvests
    if tends.harvest > 0 and self:isRipe() then
        self:harvest(tends, who)
    end
    if self:isRipe() then
        return
    end
    local element = self:elementFor(tends)
    if element ~= nil then
        self.changed = element
        map:blockChanged(self.mx, self.my)
    end
    if tends.grow > 0 and self:wants(tends) then
        self:quicken(1 + CROP_QUICK * tends.grow)
    end
end


local function amount(range)
    return love.math.random(range[1], range[2])
end


function CropBlock:hand(who, item, count)
    CropBlock.give(who, item, count, self.x + self.width / 2, self.y + self.height / 2)
end


function CropBlock.give(who, item, count, x, y)
    -- Gives something to whoever picks it, onto the ground at x, y without them or room
    if count <= 0 then
        return
    end
    local left = count
    if who ~= nil and who.receive ~= nil then
        left = who:receive(item, count)
    elseif who ~= nil and who.inventory ~= nil then
        left = Inventories.add(who.inventory, item, count)
    end
    if left > 0 then
        map.drops:spawn(item, left, x, y)
    end
end


function CropBlock:harvest(tends, who)
    -- Picked by magic: it is planted again for free, so it only gives more seeds now and then
    local more = love.math.random() < (tends.harvest - 1) * HARVEST_MORE and 1 or 0
    local automaton = who ~= nil and who.receive ~= nil and who or nil     -- A player picks theirs up from the ground
    self:hand(automaton, self:produce(), amount(self.crop.count) + more)
    self:hand(automaton, self.crop.seeds, love.math.random() < HARVEST_SEED_CHANCE and 1 or 0)
    self.grown, self.at, self.quick, self.quickUntil, self.changed = 0, map.time or 0, 1, 0, false
    Sound.at("breakDirt", self.x, self.y, {volume = 0.5, pitch = 1.4})
    map:blockChanged(self.mx, self.my)
end


-- By hand
function CropBlock:interact(who)
    who = who or Players.localPlayer
    if not self:isRipe() then
        Popups.add("Not ripe yet", self.x + self.width / 2, self.y, BLOCK_COLOR)
        return
    end
    self:hand(who, self:produce(), amount(self.crop.count))
    self:hand(who, self.crop.seeds, 1 + (love.math.random() < CROP_SEED_CHANCE and 1 or 0))
    Sound.at("breakDirt", self.x, self.y)
    self:destroy()
end


function CropBlock:pickUp(who)
    -- Taken out: a ripe one is picked, any other gives its seeds back
    if self:isRipe() then
        self:interact(who)
        return true
    end
    return Block.pickUp(self, who)
end


function CropBlock:dropItem()
    return self.crop.seeds
end


function CropBlock:breakApart()
    -- Its soil is gone
    if self:isRipe() then
        self:hand(nil, self:produce(), amount(self.crop.count))
    end
    Block.breakApart(self)
end


function CropBlock:damage()
    -- Spells and fights never hurt a field
end


function CropBlock.soilAt(mx, my, crop)
    local below = map:get(mx, my - 1)
    return below ~= nil and (below.soil == true or crop.soil ~= nil and crop.soil[below.name] == true)
end


function CropBlock.placeProblem(mx, my, class)
    -- Why it cant be planted there(see Building.target)
    return not CropBlock.soilAt(mx, my, class.crop) and "Needs " .. (class.crop.soilText or "dirt, grass or mud") .. " under it" or nil
end


function CropBlock:isHeld()
    return CropBlock.soilAt(self.mx, self.my, self.crop)
end


function CropBlock:tooltip()
    local lines = {self.crop.title or Items.displayName(self:produce())}
    if self:isRipe() then
        table.insert(lines, INTERACT_KEY:upper() .. " to pick")
    else
        local left, ready = self:timeLeft(), self.crop.tree and "A tree" or "Ripe"
        table.insert(lines, left >= 60 and string.format("%s in %d min", ready, math.ceil(left / 60)) or string.format("%s in %d s", ready, math.ceil(left)))
        if self:quickLeft() > 0 then
            table.insert(lines, string.format("Quickened, %d s", math.ceil(self:quickLeft())))
        end
        table.insert(lines, Block.pickUpHint())
    end
    return table.concat(lines, "\n")
end


-- How it looks
local function tileDraw(self, name)
    local quad = BLOCK_TILES[name]
    if quad == nil then
        return
    end
    local _, _, qw, qh = quad:getViewport()
    love.graphics.draw(TILESHEET, quad, self.x, self.y, 0, self.width / qw, self.height / qh)
end


function CropBlock:draw()
    -- Its stage changes with the clock, so it draws itself instead of going in the sprite batch
    local stage = self:stage()
    local tint = self.changed and ITEM_REGISTRY[self:produce()].tint or nil
    if tint ~= nil and stage < CROP_STAGES then
        love.graphics.setColor(0.6 + 0.4 * tint[1], 0.6 + 0.4 * tint[2], 0.6 + 0.4 * tint[3])   -- What it will be shows early
    end
    tileDraw(self, self.crop.tile .. stage)
    if stage == CROP_STAGES and self.crop.tree == nil then
        local fruit = ITEM_REGISTRY[self:produce()].tint
        if fruit ~= nil then
            love.graphics.setColor(fruit)
        end
        tileDraw(self, self.crop.tile .. "Fruit")
    end
    love.graphics.setColor(1, 1, 1, 1)
end


function CropBlock:drawGlow()
    -- Quickened: motes of light rise from it(after the light, see Map:drawGlow), fading with the last seconds
    local left = self:quickLeft()
    if left <= 0 or self:isRipe() then
        return
    end
    local fade = math.min(1, left / 8)
    local time = love.timer.getTime()
    for i = 1, 3 do
        local seed = self:variant(1000, i) / 1000
        local rise = (time * (0.35 + seed * 0.2) + seed * 7) % 1
        local x = self.x + self.width * (0.2 + 0.3 * (i - 1)) + math.sin(time * 1.6 + seed * 9) * 3
        local y = self.y + self.height * (1 - rise)
        x, y = math.floor(x / 2) * 2, math.floor(y / 2) * 2
        local shine = fade * math.sin(rise * math.pi)
        love.graphics.setColor(GROW_COLOR[1], GROW_COLOR[2], GROW_COLOR[3], shine * 0.3)
        love.graphics.rectangle("fill", x - 2, y - 2, 6, 6)
        love.graphics.setColor(GROW_COLOR[1], GROW_COLOR[2], GROW_COLOR[3], shine)
        love.graphics.rectangle("fill", x, y, 2, 2)
    end
    love.graphics.setColor(1, 1, 1, 1)
end


-- Saving
function CropBlock:hasOwnState()
    return true
end


function CropBlock:saveData()
    return {
        name = self.name, x = self.x, y = self.y, width = self.width, height = self.height,
        hpBar = {currentHP = 1, maxHP = 1, regen = 0},
        grown = self.grown, at = self.at, quick = self.quick, quickUntil = self.quickUntil, changed = self.changed,
    }
end


function CropBlock:load(data)
    Block.load(self, data)
    self.grown = math.max(0, tonumber(data.grown) or 0)
    self.at = tonumber(data.at) or map.time or 0
    self.quick = math.max(1, tonumber(data.quick) or 1)
    self.quickUntil = tonumber(data.quickUntil) or 0
    self.changed = self.crop.changes ~= nil and self.crop.changes[data.changed] ~= nil and data.changed or false
end


-- The game's own. Four peppers in one: what it was touched by while it grew decides which
registerCrop("Wheat", {seeds = "WheatSeeds", gives = "Wheat", count = {2, 3}, time = 10 * 60, tile = "wheat",
    wild = {TallGrass = 0.12}})
registerCrop("Manaroot", {seeds = "ManarootSeeds", gives = "Manaroot", count = {1, 2}, time = 15 * 60, tile = "manaroot",
    wild = {TallGrass = 0.05, Reeds = 0.1}})
registerCrop("Pepper", {seeds = "PepperSeeds", gives = "Pepper", count = {1, 3}, time = 12 * 60, tile = "pepper",
    wild = {TallGrass = 0.08, Reeds = 0.05},
    changes = {Fire = "FirePepper", Frost = "FrostPepper", Poison = "PoisonPepper", Lightning = "LightningPepper"}})

return CropBlock
