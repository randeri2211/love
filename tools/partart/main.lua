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
local MOUNT = {plain = "plain", oak = "oak", pine = "iron", cactus = "cactus", horn = "gold"}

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


local DRAW = {rod = rod, largeRod = rod, core = core, mote = mote}

function love.load()
    ToolSprites = assert(loadfile(GAME .. "/animations/toolSprites.lua"))()
    local sprites, height = ToolSprites.pack()
    local data = love.image.newImageData(ToolSprites.SHEET_W, height)
    -- The placeholders are drawn in design pixels, each one DETAIL x DETAIL sprite pixels on the sheet
    local D = ToolSprites.DETAIL
    for name, s in pairs(sprites) do
        local g = newGrid(s.w / D, s.h / D)
        DRAW[s.kind](g, s.look, name)
        for y = 0, s.h - 1 do
            for x = 0, s.w - 1 do
                local c = get(g, math.floor(x / D), math.floor(y / D))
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
