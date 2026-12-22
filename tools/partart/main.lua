-- Placeholder art for the wand and staff parts: draws every sprite in animations/toolSprites.lua into
-- assets/art32/tools.png, each in its own look(oak, pine, copper...) with shading and a dark outline
-- Run from the game folder: lovec tools/partart <full path of the game folder>
-- The sprites keep the shapes and sockets of toolSprites, so better art(by hand or tools/artgen) can replace them

local GAME = arg[2]

-- Colors by look: outline, dark, mid, light, highlight(and extras some looks use)
local function hex(h)
    return {tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255}
end
local LOOKS = {
    plain = {"303030", "6e6e6e", "989898", "bdbdbd", "e2e2e2"},
    oak = {"2a1a0e", "5a3a1e", "7f5530", "a0703f", "c08c52"},
    pine = {"2e160c", "6b3a22", "8e5233", "b06a44", "c98457"},
    cactus = {"16300f", "2f6a2a", "46913a", "6bb455", "9fd77a", spine = "efe6c0"},
    horn = {"5e5474", "b3a9cf", "d6cfec", "efebfb", "ffffff", band = "c7b2ec"},
    wood = {"2a1a0e", "5a3a1e", "7f5530", "a0703f", "c08c52"},
    copper = {"3a1a0c", "8a4320", "c06a35", "e09050", "ffc28a"},
    iron = {"25262c", "5c606c", "8a8f9c", "b8bcc8", "eef0f5"},
    gold = {"4a3208", "a07418", "d4a52a", "f0cd4e", "fff4b0"},
    slime = {"1c4a1c", "3a8a3a", "5cc05a", "8ee08a", "e2ffd8"},
    -- Off hand items: focus crystals and tome covers
    ember = {"3a0e06", "9a2a10", "e0561c", "ff9a3c", "ffe08a"},
    lancer = {"0e3a2a", "2a8a62", "4fc89a", "8ef0c8", "e6fff4"},
    arcane = {"10163e", "2a3a9a", "4a64d8", "8aa4ff", "e0e8ff"},
    siphon = {"1e0a2e", "4a1a72", "7a36b0", "b070e6", "efd8ff"},
    warding = {"10243a", "2a5a8a", "4a88c0", "86bde6", "e0f2ff"},
    arcaneTome = {"1e0e34", "4a2482", "7044b8", "a07ae6", "eadcff"},
    -- The bosses' parts, only their outline for tools/artgen: tools/partart/bossParts.py draws the real ones
    obsidian = {"120c1a", "2a1e3a", "42305a", "6a5088", "b09ad0"},
    fulgurite = {"4a3a1e", "a08a52", "d0bc80", "eee0b0", "fffbe6"},
    feather = {"12325a", "2a6aa8", "4a9ad8", "8accf2", "e6f8ff"},
    radiant = {"5e4a74", "c79ad8", "ecc8f4", "fbeaff", "ffffff"},
    storm = {"1e2236", "3e4668", "e0b428", "ffe45c", "fffbd0"},
    toadbone = {"4a4a2a", "8a8a58", "c0c08a", "e2e2b8", "fbfbe6"},
    venom = {"1c3010", "3e7420", "74b832", "b0e65a", "efffc0"},
    frozen = {"143a5e", "3a86c0", "6ab8e6", "a8e0fa", "f0fcff"},
    page = {"6a5a3a", "b0a07a", "d8ccaa", "efe6cc", "fffaee"},
}
for name, look in pairs(LOOKS) do
    for k, v in pairs(look) do
        look[k] = hex(v)
    end
    look.outline, look.dark, look.mid, look.light, look.hi = look[1], look[2], look[3], look[4], look[5]
end


-- A sprite is drawn into a grid first, then outlined: every empty pixel next to a drawn one gets the outline color
local function newGrid(w, h)
    return {w = w, h = h, px = {}}
end
local function set(g, x, y, c)
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    if x >= 0 and y >= 0 and x < g.w and y < g.h then
        g.px[y * g.w + x] = c
    end
end
local function get(g, x, y)
    if x < 0 or y < 0 or x >= g.w or y >= g.h then
        return nil
    end
    return g.px[y * g.w + x]
end
local function outline(g, c)
    local add = {}
    for y = 0, g.h - 1 do
        for x = 0, g.w - 1 do
            if get(g, x, y) == nil and (get(g, x - 1, y) or get(g, x + 1, y) or get(g, x, y - 1) or get(g, x, y + 1)) then
                table.insert(add, {x, y})
            end
        end
    end
    for i, p in ipairs(add) do
        set(g, p[1], p[2], c)
    end
end
-- Shade of a row in a body from top to bottom: light on top, dark underneath(light comes from above)
local function rowShade(look, row, rows)
    local t = rows == 1 and 0.5 or row / (rows - 1)
    if t < 0.2 then
        return look.hi
    elseif t < 0.45 then
        return look.light
    elseif t < 0.8 then
        return look.mid
    end
    return look.dark
end


-- Rods ----------------------------------------------------------------------------------------------------------------

local ToolSprites     -- Read in love.load, the rods' shapes come from it

-- What each rod's head is made of: the mount holding its cores, in its own material or a metal
local MOUNT = {plain = "plain", oak = "oak", pine = "iron", cactus = "cactus", horn = "gold",
    obsidian = "obsidian", fulgurite = "fulgurite", feather = "feather", toadbone = "toadbone"}

local function mount(g, look, shape)
    -- Every rod is a whole wand or staff: its head has a place for its cores. A wand has a ring centered on its
    -- core's socket, a collar under it and a small point past it. A staff has a cage of two prongs around both its cores that curls
    -- in at its head, with a collar where it starts. The parts are drawn over it(see ToolLook.pieces)
    local M = LOOKS[MOUNT[look]]
    local along = ToolSprites.along
    local cy = along(shape.line, shape.core)
    local style = shape.style
    if shape.core2 == nil and style ~= "ring" then
        local L = LOOKS[look]
        local function arc(r, from, to, curl, inner, outer)
            -- Along a circle round the core from one angle to another(degrees, 0 toward the head, up is positive),
            -- once over the top and once mirrored under it. curl pulls the ends in, a tendril's tip turning inward
            local step = from > to and -4 or 4
            for a = from, to, step do
                local k = (a - from) / (to - from)
                local rr = r - curl * math.max(0, k - 0.6) / 0.4
                local x = shape.core + rr * math.cos(math.rad(a))
                local dy = rr * math.sin(math.rad(a))
                set(g, x, cy - dy, outer)
                set(g, x, cy + dy, inner)
            end
        end
        if style == "tendrils" then
            -- The stick splits in two, each half curling round the core and turning in at the front
            arc(4.2, 180, 15, 2.6, L.mid, L.light)
            arc(3.2, 175, 120, 0, L.dark, L.mid)    -- Thicker near where they split
            arc(5.2, 165, 95, 0, L.dark, L.mid)     -- A thin vine wound round the outside
        elseif style == "prongs" then
            -- A cup under the core and two prongs reaching up its sides, the core the wand's point
            arc(4.3, 200, 60, 0, M.light, M.hi)
            arc(5.1, 190, 75, 0, M.mid, M.light)    -- Two pixels thick and bright, so the prongs read as metal
            for _, p in ipairs({{2.6, 4.3}, {3.6, 4.8}, {4.6, 5}, {5.4, 5}}) do  -- Each prong ends in a point, out and forward
                set(g, shape.core + p[1], cy - p[2], M.hi)
                set(g, shape.core + p[1], cy + p[2], M.light)
            end
            for y = math.floor(cy - 2), math.ceil(cy + 2) do
                set(g, shape.core - 5, y, M.light)
                set(g, shape.core - 6, y, M.dark)
            end
        else
            -- An oval setting the core is sunk in, the stick carrying on past it to a point
            for x = shape.core - 6, shape.core + 6 do
                for y = math.floor(cy - 5), math.ceil(cy + 5) do
                    local d = math.sqrt(((x - shape.core) / 5.2) ^ 2 + ((y - cy) / 4.2) ^ 2)
                    if math.abs(d - 1) < 0.17 then
                        set(g, x, y, y < cy and M.light or M.mid)
                    end
                end
            end
        end
    elseif shape.core2 == nil then
        local r = 4
        for x = shape.core - r - 1, shape.core + r + 1 do
            for y = math.floor(cy - r - 1), math.ceil(cy + r + 1) do
                local d = math.sqrt((x - shape.core) ^ 2 + (y - cy) ^ 2)
                if math.abs(d - r) < 0.7 then
                    set(g, x, y, y < cy and M.light or M.mid)
                end
            end
        end
        local cx = shape.core - r - 1
        for y = math.floor(cy - 2), math.ceil(cy + 2) do
            set(g, cx, y, M.light)
            set(g, cx - 1, y, M.dark)
        end
        for x = shape.core + r + 1, shape.head - 1 do      -- The point past the ring
            local y = math.floor(cy + 0.5)
            set(g, x, y, M.light)
            if x < shape.head - 1 then
                set(g, x, y + 1, M.mid)
            end
        end
    else
        local x0, x1 = shape.core - 6, shape.head - 2
        for x = x0, x1 do
            local k = x - x0
            local off = math.min(5.5, 1.5 + k)
            if x >= x1 - 1 then
                off = 4.5 - (x - (x1 - 1))      -- Curling in at the tip
            end
            set(g, x, cy - off, M.light)
            set(g, x, cy - off + 1, M.mid)
            set(g, x, cy + off, M.mid)
            set(g, x, cy + off - 1, M.dark)
        end
        for y = math.floor(cy - 3), math.ceil(cy + 3) do
            set(g, x0 - 1, y, M.light)
            set(g, x0 - 2, y, M.dark)
        end
    end
end


local function rod(g, look, name)
    -- A stick along its line(see ToolSprites.RODS), as thick as its thick list, grip end on the left. The look adds
    -- its markings: grain and knots, a wrapped grip, segments and spines, a spiral
    local L = LOOKS[look]
    local shape = ToolSprites.RODS[name]
    local along = ToolSprites.along
    local large = shape.w > 40
    local x0, x1 = 1, g.w - 2
    local style = shape.style
    if not large and style ~= "set" then
        x1 = shape.core - (style == "tendrils" and 4 or 5)     -- A wand's stick ends at its head(see mount)
    end
    for x = x0, x1 do
        local cy, t = along(shape.line, x), along(shape.thick, x)
        if x == x0 or x == x1 then
            t = t - 0.5         -- Rounded ends
        end
        for y = 0, g.h - 1 do
            local d = y - cy
            if math.abs(d) <= t then
                -- Light from above: the top edge bright, the underside dark
                local s = d / math.max(t, 0.5)
                local c = s < -0.6 and L.hi or s < -0.1 and L.light or s < 0.5 and L.mid or L.dark
                if look == "oak" and x % 5 == 2 and math.abs(d) < 0.6 then
                    c = L.dark      -- Grain
                elseif look == "horn" and (x + y * 2) % 5 == 0 then
                    c = L.band      -- The twist
                elseif look == "cactus" and math.abs(d) < 0.6 and x % 2 == 0 then
                    c = L.light     -- A ridge down the middle
                elseif look == "pine" and along(shape.thick, x) > 1.5 and x % 2 == 0 then
                    c = L.dark      -- The grip's wrapping
                end
                set(g, x, y, c)
            end
        end
    end
    local function line(x, y, c)
        set(g, x, y, c or L.mid)
    end
    if look == "oak" then
        -- Knots: a dark eye with a light rim
        for _, f in ipairs({0.3, 0.65}) do
            local kx = math.floor(g.w * f)
            local ky = math.floor(along(shape.line, kx) + 0.5)
            set(g, kx, ky, L.outline)
            set(g, kx + 1, ky, L.dark)
            set(g, kx, ky - 1, L.light)
        end
    elseif look == "pine" and large then
        -- Metal collars below and above the hand
        for _, cx in ipairs({shape.grip - 3, shape.grip + 8}) do
            local cy = along(shape.line, cx)
            for y = math.floor(cy - 2), math.ceil(cy + 2) do
                set(g, cx, y, LOOKS.iron.light)
                set(g, cx + 1, y, LOOKS.iron.mid)
            end
        end
    elseif look == "cactus" then
        -- Spines pointing out and forward, every few pixels
        for x = x0 + 2, x1 - 2, 3 do
            local cy, t = along(shape.line, x), along(shape.thick, x)
            if t >= 1 then
                local up = (x % 2 == 0)
                local y = up and math.floor(cy - t - 1) or math.ceil(cy + t + 1)
                set(g, x, y, L.spine)
                set(g, x + 1, up and y - 1 or y + 1, L.spine)
            end
        end
        if large then
            -- An arm that grows out of the side and turns up
            local bx = math.floor(shape.w * 0.45)
            local cy = math.floor(along(shape.line, bx))
            for y = cy - 1, cy - 4, -1 do
                set(g, bx, y, L.light)
                set(g, bx + 1, y, L.mid)
            end
            for x = bx, bx + 4 do
                set(g, x, cy - 5, L.light)
                set(g, x, cy - 4, L.mid)
            end
        end
    end
    mount(g, look, shape)
    outline(g, L.outline)
end


-- Cores ---------------------------------------------------------------------------------------------------------------

local function core(g, look)
    local L = LOOKS[look]
    local cx, cy = 3, 3
    for y = 0, g.h - 1 do
        for x = 0, g.w - 1 do
            local dx, dy = x - cx, y - cy
            local inside
            if look == "iron" then
                inside = math.abs(dx) <= 2 and math.abs(dy) <= 2       -- A square block
            elseif look == "slime" then
                inside = dx * dx + (dy - 0.3) * (dy - 0.3) * 1.3 <= 6.5 -- A squashed blob
            else
                inside = dx * dx + dy * dy <= 6.3
            end
            if inside then
                -- Light from the top left
                local t = (dx + dy + 4) / 8
                local c = t < 0.25 and L.hi or t < 0.45 and L.light or t < 0.75 and L.mid or L.dark
                set(g, x, y, c)
            end
        end
    end
    if look == "wood" then
        for x = 1, 5 do set(g, x, cy, L.dark) end           -- A ring cut around the bead
        set(g, 2, 2, L.hi)
    elseif look == "copper" then
        set(g, cx, cy, L.dark)                              -- A hole through the middle
        set(g, cx + 1, cy, L.mid)
    elseif look == "iron" then
        for _, p in ipairs({{1, 1}, {5, 1}, {1, 5}, {5, 5}}) do set(g, p[1], p[2], L.dark) end    -- Rivets
        set(g, 2, 2, L.hi)
    elseif look == "gold" then
        -- A blue gem set in the gold
        set(g, cx, cy, hex("3c6fd0"))
        set(g, cx - 1, cy, hex("6f9ff0"))
        set(g, cx, cy - 1, hex("a9cdff"))
        set(g, cx + 1, cy, hex("2a4a9a"))
        set(g, cx, cy + 1, hex("2a4a9a"))
    elseif look == "slime" then
        set(g, 2, 2, L.hi)
        set(g, 4, 4, L.dark)
    end
    outline(g, L.outline)
end


-- Motes ---------------------------------------------------------------------------------------------------------------

local function mote(g, look)
    -- A small spark that circles the core: a four pointed glint, bright in the middle. Wood is a seed with a leaf,
    -- iron a sharp shard, gold a star with a white heart
    local L = LOOKS[look]
    local c = 2
    if look == "wood" then
        for _, p in ipairs({{1, 2}, {2, 1}, {2, 2}, {2, 3}, {3, 2}, {3, 3}}) do set(g, p[1], p[2], L.mid) end
        set(g, 2, 2, L.light)
        set(g, 3, 1, hex("6fbf4a")) set(g, 4, 0, hex("4a8f30"))    -- A leaf
    elseif look == "iron" then
        for _, p in ipairs({{2, 0}, {2, 1}, {1, 2}, {2, 2}, {3, 2}, {2, 3}, {2, 4}}) do set(g, p[1], p[2], L.mid) end
        set(g, 2, 1, L.hi) set(g, 2, 2, L.light) set(g, 2, 3, L.dark)
    else
        for d = 1, 2 do
            local shade = d == 1 and L.light or L.mid
            set(g, c - d, c, shade) set(g, c + d, c, shade) set(g, c, c - d, shade) set(g, c, c + d, shade)
        end
        set(g, c, c, look == "gold" and hex("ffffff") or L.hi)
        if look == "gold" then
            set(g, 1, 1, L.mid) set(g, 3, 1, L.mid) set(g, 1, 3, L.mid) set(g, 3, 3, L.mid)
        end
    end
    outline(g, L.outline)
end


-- Off hand items -------------------------------------------------------------------------------------------------------
-- Drawn at the sheet's full detail(k sprite pixels a design pixel), like the generated wand parts: their edges, outlines
-- and shading are single sprite pixels. u, v are a pixel's middle in design pixels

local function each(g, k, f)
    for y = 0, g.h - 1 do
        for x = 0, g.w - 1 do
            local c = f((x + 0.5) / k, (y + 0.5) / k)
            if c ~= nil then
                set(g, x, y, c)
            end
        end
    end
end


local function focus(g, look, name, k)
    -- A floating crystal, lit from the left: a point on top and bottom, widest in the middle. Ember has a flame's tip,
    -- lancer is a tall narrow prism, arcane holds a rune, siphon a dark swirl
    local L = LOOKS[look]
    local narrow = look == "lancer" and 0.6 or 1
    each(g, k, function(u, v)
        local half = (v < 4 and v or v > 8 and (12 - v) or 4) * 1.5 * narrow
        local dx = u - 6
        if math.abs(dx) > half then
            return nil
        end
        local r = math.sqrt(dx * dx + (v - 6) ^ 2)
        if look == "arcane" and math.abs(math.abs(dx) - math.abs(v - 6)) < 0.35 and r < 1.6 then
            return L.outline                            -- A cross rune
        elseif look == "siphon" and math.abs(r - 1.4 - math.atan2(v - 6, dx) * 0.25) < 0.3 and r < 2.6 then
            return L.outline                            -- A swirl
        end
        if v > 9 then
            return dx < 0 and L.mid or L.dark          -- The underside in shadow
        end
        return dx < -half * 0.4 and L.light or dx < 0.4 and L.hi or dx < half * 0.6 and L.mid or L.dark
    end)
    if look == "ember" then
        set(g, 4.5 * k, 0.3 * k, L.hi) set(g, 7.2 * k, 1 * k, L.light)       -- Flickers off the tip
    end
    outline(g, L.outline)
end


local function tome(g, look, name, k)
    -- An open book seen from the front: two pages curving up from the spine in the middle, the cover under them
    local L, P = LOOKS[look], LOOKS.page
    each(g, k, function(u, v)
        if u < 0.4 or u > 19.6 then
            return v > 4 and (u < 10 and L.light or L.mid) or nil     -- The cover's edges at the sides
        end
        local out = math.abs(u - 10) / 9.6              -- 0 at the spine, 1 at the outer edge
        local top = 6 - 4.5 * out ^ 0.8
        if v > 11 then
            return L.dark
        elseif v > 10 then
            return L.mid
        elseif v < top then
            return nil
        elseif v < top + 0.6 then
            return P.hi
        elseif math.abs(u - 10) < 0.6 then
            return P.mid                                -- The spine's fold
        end
        local line = (v - top) % 1.6
        if line < 0.5 and v > top + 1.2 and v < 9.5 and out > 0.1 and out < 0.85 and math.floor(u * 1.7) % 5 ~= 0 then
            return P.dark                               -- Lines of writing
        end
        return P.light
    end)
    outline(g, L.outline)
end


local function tomeClosed(g, look, name, k)
    -- A shut book from the front: the spine down the left, page edges down the right, a diamond emblem on the cover
    local L, P = LOOKS[look], LOOKS.page
    each(g, k, function(u, v)
        if u < 2 then
            return u < 1 and L.mid or L.dark            -- The spine
        elseif u > 14 and v > 0.6 and v < 9.4 then
            return math.floor(v * 2) % 2 == 0 and P.light or P.mid     -- Page edges
        end
        local d = math.abs(u - 8.5) + math.abs(v - 5)
        if d < 1 then
            return L.light
        elseif d < 2.4 then
            return L.hi                                 -- The emblem
        end
        return v < 1.5 and L.light or v > 8.5 and L.dark or L.mid
    end)
    outline(g, L.outline)
end


local function shield(g, look, name, k)
    -- A heater shield from the front: flat top, straight sides, curving to a point, a rim and a boss in the middle.
    -- A wooden one has planks and an iron rim
    local L = LOOKS[look]
    local R = look == "wood" and LOOKS.iron or L
    each(g, k, function(u, v)
        local half = v < 12 and 6 or 6 * math.sqrt(math.max(0, 1 - ((v - 11.5) / 10.4) ^ 2))
        local dx = u - 6
        if math.abs(dx) > half - 0.3 then
            return nil
        end
        local boss = dx * dx + (v - 8.5) ^ 2
        if boss < 0.8 then
            return R.hi
        elseif boss < 4.5 then
            return dx < 0 and R.light or R.mid
        elseif math.abs(dx) > half - 1.2 or v < 0.9 then
            return dx < 0 and R.light or R.mid          -- The rim
        elseif look == "wood" and (math.abs(u - 4) < 0.3 or math.abs(u - 8) < 0.3) then
            return L.dark                               -- Between the planks
        end
        return dx < -2 and L.light or dx < 2 and L.mid or L.dark
    end)
    outline(g, L.outline)
end


-- Drawn at the sheet's full detail, the rest in design pixels
local FULL = {focus = true, tome = true, tomeClosed = true, shield = true}

local DRAW = {rod = rod, largeRod = rod, core = core, mote = mote, focus = focus, tome = tome, tomeClosed = tomeClosed,
    shield = shield}

function love.load()
    ToolSprites = assert(loadfile(GAME .. "/animations/toolSprites.lua"))()
    local sprites, height = ToolSprites.pack()
    local data = love.image.newImageData(ToolSprites.SHEET_W, height)
    -- The placeholders are drawn in design pixels, each one DETAIL x DETAIL sprite pixels on the sheet
    local D = ToolSprites.DETAIL
    for name, s in pairs(sprites) do
        local k = FULL[s.kind] and 1 or D       -- Sprite pixels a grid pixel
        local g = newGrid(s.w / k, s.h / k)
        DRAW[s.kind](g, s.look, name, D)
        for y = 0, s.h - 1 do
            for x = 0, s.w - 1 do
                local c = get(g, math.floor(x / k), math.floor(y / k))
                if c ~= nil then
                    data:setPixel(s.x + x, s.y + y, c[1], c[2], c[3], 1)
                end
            end
        end
    end
    local path = GAME .. "/assets/art32/tools.png"
    local f = assert(io.open(path, "wb"))
    f:write(data:encode("png"):getString())
    f:close()
    print("Wrote " .. path, data:getWidth() .. "x" .. data:getHeight())
    -- Where every sprite is, for the art maker(tools/artgen/sprites.py) that redraws them: name x y w h kind look style
    -- (style is a wand rod's head, see ToolSprites.RODS, and - for every other sprite)
    local lines = {}
    for i, entry in ipairs(ToolSprites.LIST) do
        local s = sprites[entry.name]
        local rod = ToolSprites.RODS[entry.name]
        local style = rod and rod.style or "-"
        table.insert(lines, table.concat({entry.name, s.x, s.y, s.w, s.h, s.kind, s.look, style}, " "))
    end
    local layout = assert(io.open(GAME .. "/tools/partart/layout.txt", "w"))
    layout:write(table.concat(lines, "\n") .. "\n")
    layout:close()
    love.event.quit()
end
