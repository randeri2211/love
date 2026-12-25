-- Helpers for items(ITEM_REGISTRY): names and icons
-- An item is a table registered by name: {displayName, maxStack, block(the block it places and looks like), tile}
-- A stack is {item, count} and can carry data of its own(a wand keeps its parts in data), items with data never stack
local ToolLook = require "animations.toolLook"

local Items = {}

local sampleBlocks = {}     -- One block of each block item, drawn as its icon


function Items.get(name)
    return ITEM_REGISTRY[name]
end


function Items.maxStack(name)
    local item = ITEM_REGISTRY[name]
    return item and item.maxStack or ITEM_STACK
end


local function copyData(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[k] = copyData(v)
    end
    return copy
end


function Items.renameOld(stack)
    -- A stack read from a save, with the items that were renamed since given their new names(ITEM_RENAMES), the parts
    -- of a tool too. Changes the stack and returns it, anything that isnt a stack comes back as it is
    if type(stack) ~= "table" then
        return stack
    end
    stack.item = ITEM_RENAMES[stack.item] or stack.item
    local parts = type(stack.data) == "table" and stack.data.parts
    if type(parts) == "table" then
        for i, name in pairs(parts) do
            parts[i] = ITEM_RENAMES[name] or name
        end
    end
    return stack
end


function Items.copy(stack, count)
    -- A new stack of the same item with its own copy of the data, count defaults to the same count
    return {item = stack.item, count = count or stack.count, data = copyData(stack.data)}
end


function Items.stackName(stack)
    -- Name of a stack, items can name it from its data(a wand is named after its rod)
    local item = ITEM_REGISTRY[stack.item]
    if item ~= nil and item.describe ~= nil and stack.data ~= nil then
        return item.describe(stack)
    end
    return Items.displayName(stack.item)
end


function Items.displayName(name)
    -- The given display name, or the registry name with spaces before capitals("CopperOre" is "Copper Ore")
    local item = ITEM_REGISTRY[name]
    if item and item.displayName then
        return item.displayName
    end
    return (name:gsub("(%l)(%u)", "%1 %2"))
end


local WHITE = {1, 1, 1, 1}      -- An icon with no tint, shared(tints are only read)


function Items.drawIcon(name, x, y, size, stack)
    -- Icon of an item in a size x size square, block items look like their block(ores with their nuggets)
    -- stack is optional, items can tint their icon from its data(a wand takes the color of its rod)
    local item = ITEM_REGISTRY[name]
    -- An item that doesnt exist, or whose icon or tile has no picture(a typo in a mod), shows the "?" instead
    if item == nil or (item.icon ~= nil and ITEM_TILES[item.icon] == nil)
            or (item.icon == nil and item.block == nil and item.tile ~= nil and BLOCK_TILES[item.tile] == nil) then
        love.graphics.draw(BLOCK_IMG.FALLBACK, x, y, 0, size / BLOCK_IMG.FALLBACK:getWidth(), size / BLOCK_IMG.FALLBACK:getHeight())
        return
    end
    if item.block ~= nil and item.icon == nil then     -- Seeds place a crop but look like seeds
        local block = sampleBlocks[name]
        if block == nil then
            block = BLOCK_REGISTRY[item.block]:new(0, 0, TILE_SIZE, TILE_SIZE)
            sampleBlocks[name] = block
        end
        if block.drawIcon ~= nil then
            block:drawIcon(x, y, size)      -- Blocks bigger than a tile shrink to fit(see blocks/bigBlock)
        else
            block.x, block.y, block.width, block.height = x, y, size, size
            block:draw()
        end
    elseif stack ~= nil and stack.data ~= nil and item.drawStack ~= nil and item.drawStack(stack, x, y, size) then
        return      -- The stack drew its own icon from its data(a wand from its parts)
    elseif item.offHand ~= nil and ToolLook.drawOffHandIcon(name, x, y, size) then
        return      -- A focus, tome or shield is its sprite from the tools sheet
    elseif item.spriteIcon and ToolLook.drawPartIcon(name, x, y, size) then
        return      -- A wand core is its sprite from the tools sheet, its glyph shows there(too small in the hand)
    elseif item.icon ~= nil then
        -- An icon from the item sheet tinted with the item color(one shape serves every material)
        local quad = ITEM_TILES[item.icon]
        local _, _, qw, qh = quad:getViewport()
        local r, g, b, a = love.graphics.getColor()
        local tint = (stack ~= nil and stack.data ~= nil and item.stackTint ~= nil and item.stackTint(stack)) or item.tint or WHITE
        love.graphics.setColor(r * tint[1], g * tint[2], b * tint[3], a * (tint[4] or 1))
        love.graphics.draw(ITEM_SHEET, quad, x, y, 0, size / qw, size / qh)
        love.graphics.setColor(r, g, b, a)
    elseif item.tile ~= nil then
        local quad = BLOCK_TILES[item.tile]
        local _, _, qw, qh = quad:getViewport()
        love.graphics.draw(TILESHEET, quad, x, y, 0, size / qw, size / qh)
    end
end

return Items
