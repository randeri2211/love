BLOCK_IMG = {}
BLOCK_IMG["FALLBACK"] = love.graphics.newImage("assets/blockFallback.png")    -- Blocks without a tile, a "?" so it stands out
BLOCK_IMG["FALLBACK"]:setFilter("nearest", "nearest")

-- Every art image with the file it came from(or how it is built), so the art can be read again while the game runs
-- (see devLink, reloadArt)
local ART_IMAGES = {}

function artImage(path, prepare)
    -- A pixel art image, kept sharp when scaled up
    -- prepare(imageData) changes the pixels before they are used, every time the file is read(see animations/toolLook)
    local image
    if prepare ~= nil then
        local data = love.image.newImageData(path)
        prepare(data)
        image = love.graphics.newImage(data)
    else
        image = love.graphics.newImage(path)
    end
    image:setFilter("nearest", "nearest")
    table.insert(ART_IMAGES, {image = image, path = path, prepare = prepare})
    return image
end


function findArt(relative)
    -- Where a picture is(relative to an art folder, "skins/player.png"): a mod's(mods/<mod>/art/<relative>, the last
    -- mod to load first, see MODS), else the art set in use, else the 32 pixel art. nil when none has it
    -- So what a player installs changes the game, like the sheets(see sheetWithOwnArt)
    local paths = {}
    for i = #MODS, 1, -1 do
        table.insert(paths, MODS[i].path .. "art/" .. relative)
    end
    table.insert(paths, ART_FOLDER .. relative)
    table.insert(paths, "assets/art32/" .. relative)
    for i, path in ipairs(paths) do
        if love.filesystem.getInfo(path, "file") ~= nil then
            return path
        end
    end
    return nil
end


local function artFolders(relative)
    -- The art set's folder and every mod's of that name, in that order(see sheetWithOwnArt)
    local folders = {ART_FOLDER .. relative}
    for i, mod in ipairs(MODS) do
        table.insert(folders, mod.path .. "art/" .. relative)
    end
    return folders
end


function builtArtImage(label, build)
    -- A pixel art image put together from more than one file, build() returns its image data(see sheetWithOwnArt)
    -- label names it when it cant be read again
    local image = love.graphics.newImage(build())
    image:setFilter("nearest", "nearest")
    table.insert(ART_IMAGES, {image = image, path = label, build = build})
    return image
end


function reloadArt()
    -- Reads every art image from its file again, into the same image so every quad and sprite using it keeps working
    -- A file that changed size cant go into the same image, those need a restart. Returns the reloaded and the failed count
    local done, failed = 0, {}
    for _, art in ipairs(ART_IMAGES) do
        local ok, data
        if art.build ~= nil then
            ok, data = pcall(art.build)
        else
            ok, data = pcall(love.image.newImageData, art.path)
        end
        if ok and data:getWidth() == art.image:getWidth() and data:getHeight() == art.image:getHeight() then
            if art.prepare ~= nil then
                art.prepare(data)
            end
            art.image:replacePixels(data)
            done = done + 1
        else
            table.insert(failed, art.path)
        end
    end
    return done, failed
end


local TILE, STEP = 16 * ART_UNIT, 17 * ART_UNIT     -- A tile and the distance to the next one, in art pixels


local function sheetWithOwnArt(path, folders, order)
    -- A sheet of cells in a row(the names in order) and every picture in the folders(<folder>/<name>.png): one named
    -- after a cell of the sheet is drawn over it, any other gets a cell of its own after them, so a new block or item
    -- (or a mod's) brings its picture without changing the sheet. A picture that isnt a tile big is stretched to one
    -- The folders go in order, a later one's picture of the same name is drawn over an earlier one's
    -- Returns the image data and the cell number of every name, from 1
    local cells = {}
    for i, name in ipairs(order) do
        cells[name] = i
    end
    local own = {}      -- {name, path}, a folder at a time and by name in it, so the cells are the same every time
    for f, folder in ipairs(folders) do
        local files = love.filesystem.getDirectoryItems(folder)
        table.sort(files)
        for _, file in ipairs(files) do
            local name = file:match("^(.+)%.png$")
            if name ~= nil then
                table.insert(own, {name = name, path = folder .. file})
            end
        end
    end
    local count = #order
    for i, picture in ipairs(own) do
        if cells[picture.name] == nil then
            count = count + 1
            cells[picture.name] = count
        end
    end
    local sheet = love.image.newImageData(path)
    local data = sheet
    if count > #order then
        data = love.image.newImageData(count * STEP, math.max(sheet:getHeight(), TILE))
        data:paste(sheet, 0, 0, 0, 0, sheet:getDimensions())
    end
    for i, entry in ipairs(own) do
        local picture = love.image.newImageData(entry.path)
        local ox, pw, ph = (cells[entry.name] - 1) * STEP, picture:getDimensions()
        for y = 0, TILE - 1 do
            for x = 0, TILE - 1 do
                data:setPixel(ox + x, y, picture:getPixel(math.floor(x * pw / TILE), math.floor(y * ph / TILE)))
            end
        end
    end
    return data, cells
end


local function cellQuads(cells, image, half)
    -- A quad for every cell of a sheet, by name. half lists the cells that only use their lower half
    local quads = {}
    for name, i in pairs(cells) do
        if half[name] then
            quads[name] = love.graphics.newQuad((i - 1) * STEP, TILE / 2, TILE, TILE / 2, image:getDimensions())
        else
            quads[name] = love.graphics.newQuad((i - 1) * STEP, 0, TILE, TILE, image:getDimensions())
        end
    end
    return quads
end


-- Tilesheet with tiles in a row and a gap after each one(16 pixels and 1 at the 16 pixel layout, ART_UNIT times that),
-- blocks draw their part of it by name, from the art folder in use(ART_FOLDER). A block of its own can bring its tile
-- as tiles/<name>.png instead(see sheetWithOwnArt)
-- Numbered tiles are variants(stone1-3, see Block:variant) or ore nugget patterns drawn over stone(ore1-4, see OreBlock)
local TILE_ORDER = {"grass", "dirt", "stone1", "stone2", "stone3", "deepstone1", "deepstone2", "deepstone3",
    "bedrock1", "bedrock2", "bedrock3", "sand", "sandstone", "snow", "ice", "bricks", "slab", "ore1", "ore2", "ore3", "ore4",
    "oakLog", "oakLeaves", "pineLog", "pineLeaves", "cactus", "tallGrass", "woodworking", "forge", "arcaneTable",
    "stoneBricks", "crackedStoneBricks", "planks", "campfire", "torch", "woodenChest", "ironChest", "arcaniteChest",
    "infusionTable", "lairStone", "altar"}
local tileCells
TILESHEET = builtArtImage(ART_FOLDER .. "blocks.png and tiles/", function()
    local data
    data, tileCells = sheetWithOwnArt(ART_FOLDER .. "blocks.png", artFolders("tiles/"), TILE_ORDER)
    TILESHEET_DATA = data       -- The pixels too, for the minimap's colors(see ui/minimap)
    return data
end)
BLOCK_TILES = cellQuads(tileCells, TILESHEET, {slab = true})    -- A slab is only the lower half, a half height block


-- Item icons that arent blocks, laid out like the tilesheet, drawn tinted by the item(see items/armor). An item of its
-- own can bring its icon as icons/<name>.png instead(item.icon = name, see sheetWithOwnArt)
local ICON_ORDER = {"helmet", "chestplate", "leggings", "boots", "bar", "rod", "largeRod", "wand", "staff", "core", "mote",
    "trinket", "focus", "scroll", "gel", "bone", "flesh", "ink", "hay", "shard", "dust", "wing", "tome", "shield"}
local iconCells
ITEM_SHEET = builtArtImage(ART_FOLDER .. "items.png and icons/", function()
    local data
    data, iconCells = sheetWithOwnArt(ART_FOLDER .. "items.png", artFolders("icons/"), ICON_ORDER)
    return data
end)
ITEM_TILES = cellQuads(iconCells, ITEM_SHEET, {})


-- UI
-- The pixel font of the whole game(see ui/pixelFont), one row of glyphs split by magenta columns, 9 pixels tall:
-- capitals use the top 7 rows, the bottom 2 are for the tails of g, j, p, q and y
-- UI_FONT_GLYPHS lists the characters in the same order as the image, a new glyph goes in both at the same spot
-- A sheet of creature frames(assets/art*/creatures): cells of w x h at the 16 pixel layout with a 1 pixel gap,
-- frames in columns and variants(colors) in rows. Returns the image and quad(column, row), both from 1
function creatureSheet(name, w, h)
    local image = artImage(findArt("creatures/" .. name .. ".png") or ART_FOLDER .. "creatures/" .. name .. ".png")
    local quads = {}
    local function quad(column, row)
        local key = column .. "," .. (row or 1)
        if quads[key] == nil then
            quads[key] = love.graphics.newQuad((column - 1) * (w + 1) * ART_UNIT, ((row or 1) - 1) * (h + 1) * ART_UNIT,
                w * ART_UNIT, h * ART_UNIT, image:getDimensions())
        end
        return quads[key]
    end
    return image, quad
end


UI_FONT_GLYPHS = " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
UI_FONT_CAP_HEIGHT = 7

local function pixelFont(scale)
    -- The font with every pixel made scale x scale, text drawn with it at scale 1 stays sharp
    local source = love.image.newImageData("assets/pixelFont.png")
    local data = love.image.newImageData(source:getWidth() * scale, source:getHeight() * scale)
    data:mapPixel(function(x, y)
        return source:getPixel(math.floor(x / scale), math.floor(y / scale))
    end)
    local font = love.graphics.newImageFont(data, UI_FONT_GLYPHS, scale)   -- One font pixel between letters
    font:setFilter("nearest", "nearest")
    return font
end
UI_FONT = pixelFont(1)      -- Titles and buttons, drawn at whole number scales by ui/pixelFont
GAME_FONT = pixelFont(2)    -- Every other text, the default font of love and Slab(drawn at 0.5 it is UI_FONT size)
