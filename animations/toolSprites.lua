-- The wand and staff part sprites on their sheet(assets/art32/tools.png): what each one is, its size, its anchor and,
-- for rods, its sockets. The off hand items(focus, tome, shield) are on it too, held upright(see ToolLook.offHand). Pure data, read by the game(animations/toolLook) and by the placeholder art maker(tools/partart)
-- Sprites are drawn at 32 art pixels to a tile, pointing right: the grip end of a rod on the left, its head on the right
-- The anchor is the point a sprite is placed by: the hand grip on a rod, the middle of a core or mote
-- A rod's sockets are where its core(core, and core2 on a large rod) sits and what its mote circles(orbit), in its own
-- pixels. A mote isnt fixed to the rod, it goes around the orbit socket(see ToolLook.orbit)
-- A part item uses the sprite named after it(OakRod, CopperCore), or the plain one of its kind tinted with its color
local ToolSprites = {}

-- The shapes below are in design pixels, 32 a tile. The sheet has DETAIL sprite pixels for every design pixel, so tools
-- are drawn finer than the world(64 a tile) while the shapes and sockets stay easy to write
ToolSprites.DETAIL = 2
ToolSprites.PIXELS = 32 * ToolSprites.DETAIL    -- Sprite pixels a tile, twice the blocks'
ToolSprites.SHEET_W = 72 * ToolSprites.DETAIL   -- Sprites are packed in rows this wide(see pack)

-- The shape every core and mote of a kind shares, so any of them fits any rod's socket, and the shape of each off hand
-- item, placed by its middle(a tome has an open picture, read while casting, and a closed one, carried while walking)
ToolSprites.KINDS = {
    core = {w = 7, h = 7, anchor = {3.5, 3.5}},
    mote = {w = 5, h = 5, anchor = {2.5, 2.5}},
    focus = {w = 12, h = 12, anchor = {6, 6}},
    tome = {w = 20, h = 12, anchor = {10, 6}},
    tomeClosed = {w = 16, h = 10, anchor = {8, 5}},
    shield = {w = 12, h = 22, anchor = {6, 11}},
}

-- Rods each have their own shape: line is the middle of the stick({x, y} points, straight between them) and thick is
-- how far it reaches to each side({x, half thickness} points), both in sprite pixels. grip, core and core2 are
-- where along it the hand holds it and where its cores sit, the sockets follow the line there(see pack), head is where
-- its head ends(the staff's cage). orbit is the ring its mote circles round the rod({along, across}: across how far over and under the rod it goes, along how far it
-- leans toward the head, times ToolLook.ORBIT_TILT) at the core, or
-- around the middle of both cores on a staff
-- A wand: a pommel and grip on the left, the shaft thinning to its head. A staff: held near its head, the long end down
-- A wand rod's style is how its head holds its core(see tools/partart mount), and sets where along it the core sits:
-- tendrils that grow round it, prongs gripping it at the tip, a ring, or a setting partway along the stick
local WAND_CORE = {tendrils = 26, prongs = 26, ring = 24, set = 20}
local WAND = {w = 32, h = 11, grip = 5, style = "tendrils", head = 30, orbit = {6, 8}}      -- Clear of the head
local STAFF = {w = 64, h = 15, grip = 47, core = 52, core2 = 60, head = 64, orbit = {9.5, 10}}
ToolSprites.RODS = {
    -- Wooden and cactus wands grow tendrils round their core, pine and horn hold it in a metal crown of prongs
    rod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1.4}, {32, 0.8}}},
    OakRod = {line = {{0, 5.5}, {10, 5.5}, {18, 4.5}, {32, 4.5}},                   -- A little crooked
        thick = {{0, 2.0}, {4, 2.0}, {5, 1.4}, {32, 0.8}}},
    PineRod = {line = {{0, 5.5}, {32, 5.5}}, style = "prongs",                     -- Straight, a wrapped grip
        thick = {{0, 2.6}, {2.5, 2.6}, {4, 2.0}, {11.5, 2.0}, {13, 0.8}, {32, 0.8}}},
    CactusRod = {line = {{0, 5.5}, {32, 5.5}},                                     -- Segments
        thick = {{0, 2.0}, {6.5, 2.0}, {7.5, 0.8}, {9, 2.0}, {15.5, 2.0}, {16.5, 0.8}, {18, 2.0}, {23, 2.0}, {24.5, 1.4}, {32, 1.4}}},
    UnicornHornRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 2.6}, {32, 0.8}},  -- A twisted horn, thin at the head
        style = "prongs"},
    largeRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.3}, {64, 1.3}}},
    LargeOakRod = {line = {{0, 7.5}, {12, 8.5}, {23.5, 7}, {35.5, 8}, {47.5, 7.5}, {64, 7.5}},     -- Gnarled, forked head
        thick = {{0, 1.3}, {45, 1.9}, {50, 2.5}, {64, 1.9}}},
    LargePineRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.3}, {64, 1.3}}},  -- Straight, metal collars
    LargeCactusRod = {line = {{0, 7.5}, {64, 7.5}},                                -- A column with an arm
        thick = {{0, 1.9}, {64, 1.9}}},
    LargeUnicornHornRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 0.7}, {64, 2.0}}},   -- Spiked foot, wide head
    -- The bosses' rods, their pictures are files of their own(assets/art32/tools, tools/partart/bossParts.py makes them)
    LancewoodRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1.8}, {32, 1.2}}, style = "prongs"},
    LargeLancewoodRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.6}, {64, 1.4}}},
    ObsidianRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1.6}, {32, 1.6}}, style = "prongs"},
    FulguriteRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1.2}, {32, 1.2}}, style = "tendrils"},
    PhoenixFeatherRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1}, {32, 2}}, style = "tendrils"},
    ToadboneRod = {line = {{0, 5.5}, {32, 5.5}}, thick = {{0, 1.4}, {32, 1.6}}, style = "prongs"},
    LargeObsidianRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.6}, {64, 1.6}}},
    LargeFulguriteRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.3}, {64, 1.3}}},
    LargePhoenixFeatherRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.2}, {64, 1.8}}},
    LargeToadboneRod = {line = {{0, 7.5}, {64, 7.5}}, thick = {{0, 1.5}, {64, 1.6}}},
}
for name, rod in pairs(ToolSprites.RODS) do
    local size = rod.line[#rod.line][1] > 40 and STAFF or WAND
    for k, v in pairs(size) do
        rod[k] = rod[k] or v
    end
    if size == WAND then
        rod.core = rod.core or WAND_CORE[rod.style]
    end
end

-- Every sprite in sheet order: its name, its kind and the look the art maker gives it
-- The plain ones(named after their kind) are grey, for parts that have no sprite of their own yet
ToolSprites.LIST = {
    {name = "rod", kind = "rod", look = "plain"},
    {name = "OakRod", kind = "rod", look = "oak"},
    {name = "PineRod", kind = "rod", look = "pine"},
    {name = "CactusRod", kind = "rod", look = "cactus"},
    {name = "UnicornHornRod", kind = "rod", look = "horn"},
    {name = "largeRod", kind = "largeRod", look = "plain"},
    {name = "LargeOakRod", kind = "largeRod", look = "oak"},
    {name = "LargePineRod", kind = "largeRod", look = "pine"},
    {name = "LargeCactusRod", kind = "largeRod", look = "cactus"},
    {name = "LargeUnicornHornRod", kind = "largeRod", look = "horn"},
    {name = "core", kind = "core", look = "plain"},
    {name = "WoodenCore", kind = "core", look = "wood"},
    {name = "CopperCore", kind = "core", look = "copper"},
    {name = "IronCore", kind = "core", look = "iron"},
    {name = "GoldCore", kind = "core", look = "gold"},
    {name = "SlimeCore", kind = "core", look = "slime"},
    {name = "mote", kind = "mote", look = "plain"},
    {name = "WoodenMote", kind = "mote", look = "wood"},
    {name = "CopperMote", kind = "mote", look = "copper"},
    {name = "IronMote", kind = "mote", look = "iron"},
    {name = "GoldMote", kind = "mote", look = "gold"},
    -- Off hand items, named after the item(items/trinkets, items/offHands), after the wand parts so their places stay
    {name = "focus", kind = "focus", look = "plain"},
    {name = "EmberFocus", kind = "focus", look = "ember"},
    {name = "LancerFocus", kind = "focus", look = "lancer"},
    {name = "ArcaneFocus", kind = "focus", look = "arcane"},
    {name = "SiphonFocus", kind = "focus", look = "siphon"},
    {name = "tome", kind = "tome", look = "plain"},
    {name = "WardingTome", kind = "tome", look = "warding"},
    {name = "ArcaneTome", kind = "tome", look = "arcaneTome"},
    {name = "tomeClosed", kind = "tomeClosed", look = "plain"},
    {name = "WardingTomeClosed", kind = "tomeClosed", look = "warding"},
    {name = "ArcaneTomeClosed", kind = "tomeClosed", look = "arcaneTome"},
    {name = "shield", kind = "shield", look = "plain"},
    {name = "WoodenShield", kind = "shield", look = "wood"},
    {name = "CopperShield", kind = "shield", look = "copper"},
    {name = "IronShield", kind = "shield", look = "iron"},
    -- The bosses' parts, last so every place before them stays
    {name = "ObsidianRod", kind = "rod", look = "obsidian"},
    {name = "FulguriteRod", kind = "rod", look = "fulgurite"},
    {name = "PhoenixFeatherRod", kind = "rod", look = "feather"},
    {name = "LargeObsidianRod", kind = "largeRod", look = "obsidian"},
    {name = "LargeFulguriteRod", kind = "largeRod", look = "fulgurite"},
    {name = "LargePhoenixFeatherRod", kind = "largeRod", look = "feather"},
    {name = "MagmaticCore", kind = "core", look = "ember"},
    {name = "RadiantCore", kind = "core", look = "radiant"},
    {name = "StormCore", kind = "core", look = "storm"},
    {name = "FrozenCore", kind = "core", look = "frozen"},
    {name = "RadiantMote", kind = "mote", look = "radiant"},
    {name = "EmberMote", kind = "mote", look = "ember"},
    {name = "StormMote", kind = "mote", look = "storm"},
    {name = "RimeMote", kind = "mote", look = "frozen"},
    {name = "ToadboneRod", kind = "rod", look = "toadbone"},
    {name = "LargeToadboneRod", kind = "largeRod", look = "toadbone"},
    {name = "VenomCore", kind = "core", look = "venom"},
    {name = "VenomMote", kind = "mote", look = "venom"},
    {name = "LancewoodRod", kind = "rod", look = "lancewood"},
    {name = "LargeLancewoodRod", kind = "largeRod", look = "lancewood"},
    {name = "OathCore", kind = "core", look = "oath"},
    {name = "BannerMote", kind = "mote", look = "banner"},
}


function ToolSprites.along(points, x)
    -- The value of a {x, value} point list at x, straight between the points and level past the ends
    if x <= points[1][1] then
        return points[1][2]
    end
    for i = 2, #points do
        local a, b = points[i - 1], points[i]
        if x <= b[1] then
            return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1])
        end
    end
    return points[#points][2]
end


function ToolSprites.rodShape(name)
    -- A rod's size, its anchor at the grip, its sockets(all on its line) and how wide its mote circles
    local rod = ToolSprites.RODS[name]
    local function on(x)
        return {x, ToolSprites.along(rod.line, x)}
    end
    local sockets = {core = on(rod.core), orbit = on(rod.core2 and (rod.core + rod.core2) / 2 or rod.core)}
    if rod.core2 ~= nil then
        sockets.core2 = on(rod.core2)
    end
    return {w = rod.w, h = rod.h, anchor = on(rod.grip), sockets = sockets, orbit = rod.orbit}
end


function ToolSprites.pack()
    -- Places every sprite on the sheet, left to right in rows of SHEET_W with a pixel between them, and returns
    -- them by name({x, y, w, h, anchor, sockets, orbit, kind, look}) and the sheet height. The game and the art maker both
    -- pack with this, so they always agree where a sprite is
    -- Sizes, anchors and sockets come out in sprite pixels(design pixels times DETAIL)
    local D = ToolSprites.DETAIL
    local function scaled(point)
        return {point[1] * D, point[2] * D}
    end
    local byName = {}
    local x, y, rowH = 0, 0, 0
    for i, entry in ipairs(ToolSprites.LIST) do
        local shape = ToolSprites.RODS[entry.name] and ToolSprites.rodShape(entry.name) or ToolSprites.KINDS[entry.kind]
        local w, h = shape.w * D, shape.h * D
        if x + w > ToolSprites.SHEET_W then
            x, y, rowH = 0, y + rowH + D, 0
        end
        local sockets = nil
        if shape.sockets ~= nil then
            sockets = {}
            for k, point in pairs(shape.sockets) do
                sockets[k] = scaled(point)
            end
        end
        byName[entry.name] = {x = x, y = y, w = w, h = h, anchor = scaled(shape.anchor), sockets = sockets,
            orbit = shape.orbit and scaled(shape.orbit), kind = entry.kind, look = entry.look}
        x = x + w + D
        rowH = math.max(rowH, h)
    end
    return byName, y + rowH
end

return ToolSprites
