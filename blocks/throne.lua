local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"
local Structures = require "world_utils.structures"
local Sound = require "world_utils.sound"

-- The throne of a boss that waits in its lair instead of being summoned(the Knight Lord, see structures/knightCastle):
-- the boss sits on it until every guard is dead and a player comes within LORD_WAKE tiles, then it stands up and the way in is
-- sealed like at an altar(see blocks/summoningAltar). When the fight ends without a win it sits down again, once it is
-- beaten the throne stays empty. Drawn two tiles wide and three high from its own tile
-- It keeps lairId(its structure) and boss(the entity on it)
local Throne = Block:new()
Throne.solid = false
Throne.noItem = true
Throne.drop = false
Throne.light = CASTLE_LIGHT
registerBlock("Throne", Throne)

local images = {}


function Throne:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Throne"
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge
    block.lairId, block.boss = nil, nil     -- Set when its lair is made(see Map:stampStructures)
    return block
end


function Throne:damage()
    -- Nothing breaks it, spells pass through
end


function Throne:taken()
    -- True while its boss sits on it: not beaten, and not up fighting. A joined computer's copy of the boss doesnt know
    -- its lair, so any of its kind near counts
    if self.lairId == nil or Structures.isCleared(self.lairId) then
        return false
    end
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.name == self.boss then
            local x, y = enemy.body:getWorldCenter()
            if enemy.lairId == self.lairId or distance(x, y, self.x, self.y) < LORD_LEASH * TILE_SIZE then
                return false
            end
        end
    end
    return true
end


function Throne:hall()
    -- Love x of the walls on both sides of it, at the height of a head
    local y = self.y - TILE_SIZE * 1.5
    local left, right = self.x, self.x + self.width
    for i = 1, 60 do
        if map:solidAt(left - 1, y) ~= nil then break end
        left = left - TILE_SIZE
    end
    for i = 1, 60 do
        if map:solidAt(right + 1, y) ~= nil then break end
        right = right + TILE_SIZE
    end
    return left, right
end


function Throne:wake()
    local class = ENTITY_REGISTRY[self.boss]
    if class == nil then
        return
    end
    -- Made with its feet on the floor
    local boss = class:new(self.x + self.width / 2, self.y)
    boss.body:setPosition(self.x + self.width / 2, self.y + self.height - boss.height / 2 - 1)
    -- Closed first: an open gate would count as part of the hall
    Structures.sealDoors(self.lairId)
    local left, right = self:hall()
    boss.lairId = self.lairId
    boss.altarX, boss.altarY = (left + right) / 2, self.y
    boss.arena = (right - left) / 2 / TILE_SIZE
    local state = map.structures[self.lairId]
    boss.guardLevel = state and state.level
    map.enemies:addEnemy(boss)
    Sound.at("bossWake", self.x, self.y, {reach = 2})
    boss:update(0)
    if uihandler ~= nil then
        uihandler:toast("The " .. (class.displayName or self.boss) .. " stands up", BOSS_COLOR)
    end
end


function Throne:update(dt)
    -- Only the host's thrones wake anyone(a joined computer doesnt run its blocks)
    if self.lairId == nil or Structures.guardsLeft(self.lairId) > 0 or not self:taken() then
        return
    end
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if math.abs(px - self.x) <= LORD_WAKE * TILE_SIZE and math.abs(py - self.y) <= 8 * TILE_SIZE
            and map:castRay(px, py, self.x + self.width / 2, self.y) == nil then
            self:wake()
            return
        end
    end
end


function Throne:draw()
    local name = self:taken() and "throneLord" or "throne"
    if images[name] == nil then
        images[name] = artImage(findArt("creatures/" .. name .. ".png") or ART_FOLDER .. "creatures/" .. name .. ".png")
    end
    local image = images[name]
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, self.x + self.width / 2, self.y + self.height, 0, ART_SCREEN, ART_SCREEN, image:getWidth() / 2, image:getHeight())
end


function Throne:hasOwnState()
    return true     -- Its lair and boss have to be saved
end


function Throne:load(data)
    Block.load(self, data)
    self.lairId = type(data.lairId) == "string" and data.lairId or nil
    self.boss = type(data.boss) == "string" and data.boss or nil
end

return Throne
