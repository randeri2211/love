local HPBar = require "components.hpBar"
local Popups = require "world_utils.popups"
local Flora = require "world_utils.flora"
local Sound = require "world_utils.sound"
local Block = {}
registerBlock("Block",Block)
Block.abstract = true   -- The base of every block, not a block of its own(read with rawget so block types dont inherit it)
Block.solid = true      -- Trees and plants are not(see blocks/floraBlock), the map treats them as air for hitboxes and rays
Block.heals = true      -- Damage goes away when nothing hits it for a while(see Map:healBlocks)
Block.sound = "Stone"   -- What it sounds like when dug and broken: break<sound>(see world_utils/sound)
Block.step = nil        -- What walking on it sounds like when that isnt its sound: step<step>(see world_utils/footsteps)

local TOO_HARD_COLOR = {1, 0.62, 0.45}

function Block:new(x, y, width, height)
    -- Block Variables
    local block = {}
    setmetatable(block, self)
    self.__index = self

    if x == nil then
        return block
    end

    block.width = width
    block.height = height
    block.name = "Block"
    block.type = "Block"
    block.hpBar = HPBar(BASE_BLOCK_HP, BASE_BLOCK_HP, 0)
    block.imagePath = "FALLBACK"
    block.image = BLOCK_IMG[block.imagePath]
    block.tile = nil        -- Name in BLOCK_TILES, when set the block draws that part of the tilesheet instead of its image
    block.tint = nil        -- Color multiplied into the tile, lets one tile serve several blocks
    block.x = x
    block.y = y
    block.damageThreshold = 1

    block.mx, block.my = loveToMap(x, y)
    
    if x == nil then
        return block
    end
    -- Adjust y to block size
    if height ~= TILE_SIZE then
        if block.y % TILE_SIZE == 0 then
            block.y = block.y + TILE_SIZE - height
        end
    end
    -- Round x to tiles
    if block.x % TILE_SIZE ~= 0 then
        block.x = block.x - (block.x % TILE_SIZE)
    end
    
    return block
end


-- Block Functions
function Block:draw()
    if self.tile ~= nil then
        -- Part of the tilesheet stretched over the block, tinted if the block has a tint
        local quad = BLOCK_TILES[self.tile]
        local _, _, qw, qh = quad:getViewport()
        if self.tint ~= nil then
            love.graphics.setColor(self.tint)
        end
        love.graphics.draw(TILESHEET, quad, self.x, self.y, 0, self.width / qw, self.height / qh)
        love.graphics.setColor(1, 1, 1, 1)
    else
        love.graphics.draw(self.image, self.x, self.y, 0, self.width / self.image:getWidth(), self.height / self.image:getHeight())
    end
end


function Block:addToBatch(batch)
    -- A plain tile block goes in its chunk's sprite batch instead of being drawn on its own(see Map:draw), true when it did
    -- Blocks that draw themselves(a mana block, machines) return false and are drawn every frame, block types whose
    -- look is only tiles can add those tiles themselves(see OreBlock)
    if self.draw ~= Block.draw or self.tile == nil then
        return false
    end
    local quad = BLOCK_TILES[self.tile]
    local _, _, qw, qh = quad:getViewport()
    local c = self.tint
    if c ~= nil then
        batch:setColor(c[1], c[2], c[3], c[4] or 1)
    end
    batch:add(quad, self.x, self.y, 0, self.width / qw, self.height / qh)
    batch:setColor(1, 1, 1, 1)
    return true
end


function Block:damage(dmg, power, source)
    -- power is checked against the hardness(a spell passes its dig cap, see Form:digReach), dmg is what the block loses
    -- (only spells with a Dig rune get here, see Form:hit, with part of their damage)
    -- source is what hit it, a spell or a creature clawing at it, nil when unknown(only mana blocks use it)
    power = power or dmg
    -- Development: blocks break on any hit, the bottom of the world still holds
    if DEBUG_ONE_HIT_BLOCKS and self.damageThreshold ~= math.huge then
        self:breakApart()
        return
    end
    if power > self.damageThreshold then
        -- A tree or cactus growing on it makes it slower to break, same hardness but more to dig through
        local above = map:get(self.mx, self.my + 1)
        if above ~= nil and above.rootScale ~= nil then
            dmg = dmg / above.rootScale
        end
        local cracks = self:cracks()
        self.hpBar.currentHP = self.hpBar.currentHP - dmg
        map:blockChanged(self.mx, self.my)      -- Its cracks show on every computer(see network/blockSync)
        if self:cracks() ~= cracks then
            map:redraw(self.mx, self.my)
        end
        if self.hpBar.currentHP > 0 then
            Sound.at("break" .. self.sound, self.x, self.y, {volume = 0.35, pitch = 1.5})
        end
        if self.hpBar.currentHP <= 0 then
            self:breakApart()
        else
            map:blockHurt(self)
        end
    else
        self:tooHard(source)
    end
end


function Block:cracks()
    -- How cracked it looks: 0 while it is (nearly) whole, up to #BLOCK_CRACKS just before it breaks
    local left = self.hpBar.currentHP / self.hpBar.maxHP
    local stage = 0
    for i, part in ipairs(BLOCK_CRACKS) do
        if left <= part then
            stage = i
        end
    end
    return stage
end


function Block:tooHard(source)
    -- A digging spell bounced off: tells its player that a better wand is needed, not more damage
    -- Other spells stay quiet, a fight next to a stone wall isnt mining
    local who = type(source) == "table" and source.digs and source.player or nil
    if who == nil or not require("entities.players").isPlayer(who) then
        return
    end
    local now = love.timer.getTime()
    if now < (who.tooHardAt or 0) then
        return
    end
    who.tooHardAt = now + TOO_HARD_TIME
    Popups.add("Too hard", self.x + self.width / 2, self.y - TILE_SIZE * 0.4, TOO_HARD_COLOR)
    Sound.at("breakStone", self.x, self.y, {volume = 0.3, pitch = 2.4})      -- A clink
end


function Block:needsDig(source)
    -- A spell without a Dig rune hit it, which does nothing. A player who keeps at it is told why, a stray shot isnt
    local who = type(source) == "table" and source.player or nil
    if who == nil or self.damageThreshold == math.huge or not require("entities.players").isPlayer(who) then
        return
    end
    local now = love.timer.getTime()
    local last = who.noDig
    if last == nil or last.block ~= self or now - last.time > NEEDS_DIG_TIME then
        last = {block = self, count = 0}
        who.noDig = last
    end
    last.count, last.time = last.count + 1, now
    if last.count >= NEEDS_DIG_HITS and now >= (who.tooHardAt or 0) then
        who.tooHardAt = now + TOO_HARD_TIME
        Popups.add("Needs a Dig rune", self.x + self.width / 2, self.y - TILE_SIZE * 0.4, TOO_HARD_COLOR)
    end
end


function Block:dropItem()
    -- Item the block leaves when broken: drop on the class(like Grass dropping Dirt), itself by default, false for none
    if self.drop == false then
        return nil
    end
    return self.drop or self.name
end


function Block:breakApart()
    -- Broken by damage: the block goes and its item pops out of where it was
    Sound.at("break" .. self.sound, self.x, self.y)
    local item = self:dropItem()
    if item ~= nil then
        map.drops:spawn(item, 1, self.x + self.width / 2, self.y + self.height / 2)
    end
    self:destroy()
    Block.fallFrom(self.mx, self.my)
end


function Block.asBackground(class)
    -- Makes a block type stand in the background(crafting stations, a mana battery): creatures, light and spells go
    -- through it, and a player takes it back up by hand(see pickUp), as spells cant dig it out
    class.solid = false
    class.background = true
end


function Block.asManaNode(class, glass)
    -- Makes a block type part of a mana network(see world_utils/manaNetwork). glass is where its mana shows, for fillGlass:
    -- {x, y, width, height} in a picture of {of = {width, height}} pixels
    class.manaNode = true
    class.glass = glass
    class.netLive = {"networkOn"}               -- What the host tells everyone as it changes(see network/liveSync)
    class.netVolatile = {networkOn = true}      -- What its screen never changes(see network/screenSync)

    function class.fillGlass(x, y, w, h, fill)
        -- The mana behind its glass, 0 to 1 full, when its picture is drawn in that box
        local sx, sy = w / glass.of[1], h / glass.of[2]
        require("world_utils.manaShader").fill(x + glass[1] * sx, y + glass[2] * sy, glass[3] * sx, glass[4] * sy, fill)
    end

    function class:beamPoint()
        -- Where network beams leave it: the middle of its glass
        local x, y, w, h = self:box()
        return x + (glass[1] + glass[3] / 2) / glass.of[1] * w, y + (glass[2] + glass[4] / 2) / glass.of[2] * h
    end
end


function Block.live(class, ...)
    -- Adds fields a mana node changes on its own: told to everyone, and never changed by its screen
    for i, field in ipairs({...}) do
        table.insert(class.netLive, field)
        class.netVolatile[field] = true
    end
end


function Block.pickUpHint()
    return "Shift+" .. INTERACT_KEY:upper() .. " to pick up"
end


function Block:hasContents()
    -- True while it holds something, then it cant be picked up. Blocks with slots answer for them
    return false
end


function Block:pickUp(who)
    -- Shift and the interact key on a background block(see Player:interactAt): back into the inventory, or onto the
    -- ground when there is no room. True when it was taken
    local x, y = self.x + self.width / 2, self.y
    local refused = nil
    if self:hasContents() then
        refused = "Empty it first"
    elseif self.manaNode and ((self.networkOwner or who.name) ~= who.name or not require("world_utils.manaNetwork").ownedBy(self, who)) then
        refused = "Another player's mana network"
    end
    if refused ~= nil then
        require("world_utils.popups").add(refused, x, y, BLOCK_COLOR)
        return false
    end
    local item = self:dropItem()
    if item ~= nil and require("items.inventories").add(who.inventory, item, 1) > 0 then
        map.drops:spawn(item, 1, x, y)
    end
    Sound.at("break" .. self.sound, self.x, self.y)
    local cells = self.cells ~= nil and self:cells() or {{self.mx, self.my}}
    self:destroy()
    for i, cell in ipairs(cells) do
        Block.fallFrom(cell[1], cell[2])
    end
    return true
end


function Block.fallFrom(x, y)
    -- Map cell x, y was just emptied: whatever grew on it comes down, so do blocks it was holding up(torches)
    Flora.fell(map, x, y)
    for i, side in ipairs({{-1, 0}, {1, 0}, {0, -1}, {0, 1}}) do
        local sx, sy = x + side[1], y + side[2]
        local block = map:get(sx, sy)
        if block ~= nil and block.needsSupport and not block:isHeld() then
            block:breakApart()
        end
    end
end


function Block.supported(x, y)
    -- True when a solid block is next to map cell x, y(what a torch needs to stay up)
    return map:isSolid(x - 1, y) or map:isSolid(x + 1, y) or map:isSolid(x, y - 1) or map:isSolid(x, y + 1)
end


function Block:isHeld()
    -- A block that needs support still has it(a big one by any of its cells, see BigBlock)
    return Block.supported(self.mx, self.my)
end


function Block:hasOwnState()
    -- True when saving only the block type would lose something, then the map saves the whole block
    -- Block types with more state(like a chest) should add their own check here
    return self.hpBar.currentHP < self.hpBar.maxHP or self.width ~= TILE_SIZE or self.height ~= TILE_SIZE
        or self.networkOwner ~= nil
end


function Block:variant(count, salt)
    -- Repeatable pick from 1 to count for this block, from its map position(salt makes separate picks unrelated)
    -- Neighbors look different but a block always looks the same, so nothing about it needs saving
    local v = math.sin(self.mx * 127.1 + self.my * 311.7 + (salt or 0) * 74.7) * 43758.5453
    return math.floor((v - math.floor(v)) * count) + 1
end


function Block:contains(x, y)
    -- True when a love point is inside the block box(blocks shorter than a tile sit at the bottom of it)
    return x >= self.x and x <= self.x + self.width and y >= self.y and y <= self.y + self.height
end


function Block:destroy()
    -- The map removes the hitbox and gives the newly exposed neighbors theirs
    map:set(self.mx, self.my, nil)
end


function Block:generateHitbox(body)
    -- Hitbox of this block as a fixture on its chunk body(see Map:refreshHitbox), the same box the block is drawn in
    -- The fixture knows its block, so contacts and queries find the block straight from it
    if self.fixture == nil then
        self.shape = love.physics.newRectangleShape(self.x + self.width / 2, self.y + self.height / 2, self.width, self.height)
        self.fixture = love.physics.newFixture(body, self.shape, 1)
        self.fixture:setCategory(BLOCKS_CATEGORY)
        self.fixture:setGroupIndex(-BLOCKS_CATEGORY)
        self.fixture:setUserData(self)
    end
end


function Block:destroyHitbox()
    if self.fixture ~= nil then
        if not self.fixture:isDestroyed() then
            self.fixture:destroy()
        end
        self.fixture = nil
        self.shape = nil
    end
end

function Block:load(blockTable)
    self.hpBar = blockTable.hpBar
    self.networkOwner = blockTable.networkOwner     -- A mana node's owner(see world_utils/manaNetwork)
    -- self.imagePath = blockTable.imagePath
    -- self.image = BLOCK_IMG[self.imagePath]
end

return Block