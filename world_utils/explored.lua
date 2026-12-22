local Players = require "entities.players"
local Lighting = require "world_utils.lighting"

-- What the local player has seen of the world, for the map(see ui/minimap): a few times a second every tile on the screen
-- with enough light on it is remembered as it looks then. The dark inside of the ground stays unknown, and a tile that
-- changes out of sight keeps its old look until it is seen again
-- Each computer keeps its own player's. A world's owner has it saved in their player folder, a joined player's lasts
-- until they leave. It is kept on the map(map.seen): {chunks = {[key] = {[cell] = color number}}, colors, numbers}
local Explored = {}

local AIR = {0.1, 0.12, 0.2, 1}
local MACHINE = {0.55, 0.9, 1, 1}       -- Batteries, conduits and anchors
local FALLBACK = {0.5, 0.5, 0.5, 1}
local SIZE = 32                         -- Cells along a side of a remembered piece, part of the save

local nextLook = 0
local tileColors = {}   -- Tile name -> its average color, from the tilesheet
local sheetData = nil


local function tileColor(tile)
    -- The average color of a tile's opaque pixels
    if tileColors[tile] == nil then
        sheetData = TILESHEET_DATA      -- With the tiles blocks and mods bring of their own(see sheetWithOwnArt)
        local qx, qy, qw, qh = BLOCK_TILES[tile]:getViewport()
        local r, g, b, n = 0, 0, 0, 0
        for x = qx, qx + qw - 1 do
            for y = qy, qy + qh - 1 do
                local pr, pg, pb, pa = sheetData:getPixel(x, y)
                if pa > 0.5 then
                    r, g, b, n = r + pr, g + pg, b + pb, n + 1
                end
            end
        end
        tileColors[tile] = n > 0 and {r / n, g / n, b / n, 1} or FALLBACK
    end
    return tileColors[tile]
end


local function blockColor(block)
    if block.ore ~= nil then
        return block.ore.color
    elseif block.manaNode or block.name == "BlockPart" then
        return MACHINE
    elseif block.tile ~= nil and BLOCK_TILES[block.tile] ~= nil then
        local c = tileColor(block.tile)
        if block.tint ~= nil then
            return {c[1] * block.tint[1], c[2] * block.tint[2], c[3] * block.tint[3], 1}
        end
        return c
    end
    return FALLBACK
end


local function memory()
    map.seen = map.seen or {chunks = {}, colors = {}, numbers = {}}
    return map.seen
end


local function colorNumber(seen, c)
    -- Colors are kept once in a list, a tile only has its number
    local name = string.format("%02x%02x%02x", math.min(255, math.floor(c[1] * 255 + 0.5)),
        math.min(255, math.floor(c[2] * 255 + 0.5)), math.min(255, math.floor(c[3] * 255 + 0.5)))
    if seen.numbers[name] == nil then
        table.insert(seen.colors, {tonumber(name:sub(1, 2), 16) / 255, tonumber(name:sub(3, 4), 16) / 255,
            tonumber(name:sub(5, 6), 16) / 255, name = name})
        seen.numbers[name] = #seen.colors
    end
    return seen.numbers[name]
end


local function place(mx, my)
    local cx, cy = math.floor(mx / SIZE), math.floor(my / SIZE)
    return cx .. "," .. cy, (my - cy * SIZE) * SIZE + (mx - cx * SIZE) + 1
end


function Explored.remember(mx, my, block)
    -- A map cell as it looks now, nil for air
    local seen = memory()
    local key, cell = place(mx, my)
    seen.chunks[key] = seen.chunks[key] or {}
    seen.chunks[key][cell] = colorNumber(seen, block == nil and AIR or blockColor(block))
end


function Explored.colorAt(mx, my)
    -- The color a map cell had when it was last seen, nil when it never was
    local seen = memory()
    local key, cell = place(mx, my)
    local chunk = seen.chunks[key]
    return chunk ~= nil and seen.colors[chunk[cell]] or nil
end


function Explored.look(left, top, right, bottom)
    -- Remembers the lit tiles of a love area
    for tx = math.floor(left / TILE_SIZE), math.floor(right / TILE_SIZE) do
        for ty = math.floor(top / TILE_SIZE), math.floor(bottom / TILE_SIZE) do
            local x, y = (tx + 0.5) * TILE_SIZE, (ty + 0.5) * TILE_SIZE
            local r, g, b = Lighting.at(x, y)
            if math.max(r, g, b) >= MAP_SEEN_LIGHT then
                local mx, my = tx + map.center.x + 1, map.center.y + 1 - ty       -- The inverse of Map:mapToTile
                local block, loaded = map:peek(mx, my)
                if loaded then
                    Explored.remember(mx, my, block)
                end
            end
        end
    end
end


function Explored.update()
    -- Every frame after the light is worked out, what is on the screen now
    local now = love.timer.getTime()
    if now < nextLook or Players.localPlayer == nil then
        return
    end
    nextLook = now + MAP_LOOK_TIME
    local x, y = game_cam:position()
    local w, h = love.graphics.getDimensions()
    Explored.look(x - w / 2, y - h / 2, x + w / 2 - 1, y + h / 2 - 1)
end


function Explored.toData()
    -- For the save: the colors, and every piece as runs of "count:number", 0 for cells not seen
    local seen = memory()
    local data = {colors = {}, chunks = {}}
    for i, color in ipairs(seen.colors) do
        data.colors[i] = color.name
    end
    for key, chunk in pairs(seen.chunks) do
        local runs, last, count = {}, chunk[1] or 0, 0
        for cell = 1, SIZE * SIZE do
            local number = chunk[cell] or 0
            if number ~= last then
                table.insert(runs, count .. ":" .. last)
                last, count = number, 0
            end
            count = count + 1
        end
        table.insert(runs, count .. ":" .. last)
        data.chunks[key] = table.concat(runs, ",")
    end
    return data
end


function Explored.fromData(data)
    -- What was seen before the save, nothing for a world saved without it
    map.seen = nil
    if type(data) ~= "table" or type(data.colors) ~= "table" or type(data.chunks) ~= "table" then
        return
    end
    local seen = memory()
    for i, name in ipairs(data.colors) do
        seen.colors[i] = {(tonumber(name:sub(1, 2), 16) or 0) / 255, (tonumber(name:sub(3, 4), 16) or 0) / 255,
            (tonumber(name:sub(5, 6), 16) or 0) / 255, name = name}
        seen.numbers[name] = i
    end
    for key, text in pairs(data.chunks) do
        local chunk, cell = {}, 1
        for count, number in text:gmatch("(%d+):(%d+)") do
            number = tonumber(number)
            for i = cell, math.min(SIZE * SIZE, cell + tonumber(count) - 1) do
                chunk[i] = number > 0 and number or nil
            end
            cell = cell + tonumber(count)
        end
        seen.chunks[key] = chunk
    end
end

return Explored
