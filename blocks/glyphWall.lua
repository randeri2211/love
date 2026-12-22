local Block = require "blocks.block"
local Players = require "entities.players"
local HPBar = require "components.hpBar"
local MagicCircle = require "magic.magicCircle"
local Knowledge = require "magic.knowledge"
local Levels = require "components.stats.levels"
local Biomes = require "world_utils.biomes"
local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- A wall with a rune carved into it: reading it(the interact key) adds the rune to the grimoire(see magic/knowledge)
-- A boss lair's teaches that boss's rune. A mage tower's(towerId) teaches every reader one rune they dont know yet, once,
-- and shows each player the one it has for them. DEBUG_GLYPH_WALL_KEY places one for testing
-- Its glyph glows until the reader knows the rune
-- In a boss lair(lairId) it is sealed until the boss is beaten(see world_utils/structures), a dark chain over it
local GlyphWall = Block:new()
registerBlock("GlyphWall", GlyphWall)
GlyphWall.noItem = true     -- Part of a shrine, not something to carry

function GlyphWall:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "GlyphWall"
    block.tile = "bricks"
    block.tint = {0.5, 0.48, 0.6, 1}    -- Old grey shrine stone, so any rune color stands out on it
    block.damageThreshold = math.huge   -- Shrines cant be dug out
    block.hpBar = HPBar(1, 1, 0)
    block.rune = "Fire"                 -- The rune it teaches, set when it is placed

    return block
end


function GlyphWall:runeFor(who)
    -- The name of the rune it has for a player: its own, or in a mage tower the one it taught them or would teach them
    local knowledge = who and who.knowledge
    if self.towerId == nil then
        return self.rune
    end
    if knowledge ~= nil and knowledge.read[self.towerId] ~= nil then
        return knowledge.read[self.towerId]
    end
    return require("world_utils.structures").glyphFor(self.towerCell, self.towerLevel, function(name)
        return Knowledge.knows(knowledge, name)
    end) or self.rune
end


function GlyphWall:draw()
    Block.draw(self)
    local name = self:runeFor(Players.localPlayer)
    local rune = RUNE_REGISTRY[name]
    if rune == nil or rune.glyph == nil then
        return
    end
    -- Bright and pulsing while it still has something to teach, faint once the rune is known
    local viewer = Players.localPlayer      -- Faint once this computer's player knows it
    local known = Knowledge.knows(viewer and viewer.knowledge, name)
    local alpha = known and 0.35 or 0.75 + 0.25 * math.sin(love.timer.getTime() * 3)
    local sealed = self:isSealed()
    if sealed then
        alpha = 0.18
    end
    local cx, cy = self.x + self.width / 2, self.y + self.height / 2
    love.graphics.push("all")
    -- A dark seal carved into the stone, a soft glow, then the glyph
    love.graphics.setColor(0.06, 0.05, 0.1, 0.85)
    love.graphics.circle("fill", cx, cy, self.width * 0.46, 20)
    love.graphics.setBlendMode("add")
    love.graphics.setColor(rune.color[1], rune.color[2], rune.color[3], alpha * 0.25)
    love.graphics.circle("fill", cx, cy, self.width * 0.42, 20)
    love.graphics.setBlendMode("alpha")
    love.graphics.setColor(rune.color[1], rune.color[2], rune.color[3], alpha)
    MagicCircle.drawGlyph(rune.glyph, cx, cy, self.width * 0.32, 1.5)
    if sealed then
        -- Two dark bars crossed over the seal
        love.graphics.setColor(0.12, 0.1, 0.16, 0.9)
        love.graphics.setLineWidth(3)
        local r = self.width * 0.4
        love.graphics.line(cx - r, cy - r, cx + r, cy + r)
        love.graphics.line(cx - r, cy + r, cx + r, cy - r)
    end
    love.graphics.pop()
end


function GlyphWall:isSealed()
    return self.lairId ~= nil and not require("world_utils.structures").isCleared(self.lairId)
end


function GlyphWall:interact(who)
    -- Reading the wall, the reader's grimoire remembers where the rune was found, and only the reader learns it
    who = who or Players.localPlayer
    local shown = who == Players.localPlayer    -- Messages only on the reader's own screen
    if self:isSealed() then
        if shown then
            uihandler:toast("The glyph is sealed until the lair's guardian is beaten")
        end
        return
    end
    local rune = self:runeFor(who)
    local biome = Biomes.surface(math.floor(self.x / TILE_SIZE), map.seed, map.settings)
    local where = "A glyph wall in the " .. biome.name
    if Knowledge.discover(who.knowledge, rune, where) then
        if self.towerId ~= nil then
            who.knowledge.read[self.towerId] = rune
        end
        local x, y = who.body:getWorldCenter()
        Sound.to(who, "learn")
        Popups.add("Learned " .. rune, x, y - PLAYER_HEIGHT, RUNE_REGISTRY[rune].color)     -- Shows on every computer
        if shown then
            uihandler:toast("You learned the " .. rune .. " rune", RUNE_REGISTRY[rune].color)
        end
        Levels.gain(who, RUNE_XP)
    elseif shown then
        uihandler:toast("You already know " .. rune)
    end
end


function GlyphWall:hasOwnState()
    -- Its rune has to be saved
    return true
end


function GlyphWall:load(data)
    Block.load(self, data)
    self.lairId = type(data.lairId) == "string" and data.lairId or nil
    if type(data.towerId) == "string" and type(data.towerCell) == "number" and type(data.towerLevel) == "number" then
        self.towerId, self.towerCell, self.towerLevel = data.towerId, data.towerCell, data.towerLevel
    end
    if RUNE_REGISTRY[data.rune] ~= nil then
        self.rune = data.rune
    end
end

return GlyphWall
