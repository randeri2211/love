-- The looks a player can pick for the windows(see ui/theme, Theme.set)
-- A look has its colors and how it draws a window frame, everything else asks for a color by what it is for,
-- so a new look is one more table here and no screen has to know about it
-- frame gets a brush that paints in art pixels(2 screen pixels each) with rect(x, y, w, h, color), dot(x, y, color)
-- and speckle(x, y, w, h, colors, one in how many pixels), the size of the frame and the height of its title strip(0
-- without a title)
local Themes = {list = {}, byName = {}}

local EDGE = 4      -- Art pixels of frame around a window


local function hex(text, alpha)
    return {tonumber(text:sub(1, 2), 16) / 255, tonumber(text:sub(3, 4), 16) / 255, tonumber(text:sub(5, 6), 16) / 255, alpha or 1}
end


local function shade(color, k)
    return {math.min(1, color[1] * k), math.min(1, color[2] * k), math.min(1, color[3] * k), color[4]}
end


function Themes.add(look)
    -- look: {name, title, light(true when text is dark on a light panel), colors, frame}
    table.insert(Themes.list, look)
    Themes.byName[look.name] = look
end


-- Deep blue panels with thin brass lines and a jewel in each corner
Themes.add({
    name = "brass",
    title = "Night and brass",
    colors = {
        panel = hex("161a33"), panelLight = hex("1f2547"), title = hex("1f2547"), edge = hex("b8873a"),
        glow = hex("7fd6ff"), gold = hex("f0c566"), text = hex("e8e2d0"), textDim = hex("8f94b5"),
        header = hex("f0c566"), good = hex("9fdc8c"), bad = hex("ff8478"), danger = hex("ff7a72"),
        magic = hex("8fdcff"), titleText = hex("f7dc96"),
        button = hex("262d55"), buttonHover = hex("38427a"), buttonPressed = hex("6d4d1f"), selected = hex("6d4d1f"),
        buttonEdge = hex("7a6236"), buttonLight = hex("4a5594", 0.6), buttonText = hex("f2e9cf"), buttonDim = hex("7f84a6"), cardHover = hex("2c3566"),
        input = hex("0f1226"), inputEdge = hex("3a4170"),
        slot = hex("0f1226"), slotDark = hex("3a4170"), slotLight = hex("3a4170"), slotHover = hex("7fd6ff"),
        slotSelected = hex("f0c566"), hotbarSlot = hex("1b2146"), label = hex("e8e2d0", 0.35), stage = hex("0f1226"),
        barBack = hex("0b0d1c", 0.9), barEdge = hex("b8873a"),
        overlay = hex("161a33"), banner = hex("f7dc96"), bannerShadow = hex("5d4726"), skyText = hex("d5d3e6"),
    },
    frame = function(brush, w, h, titleH, random)
        local line, bright, dark = hex("b8873a"), hex("f0c566"), hex("5d4726")
        brush.rect(0, 0, w, h, hex("0a0c1a"))
        brush.rect(1, 1, w - 2, h - 2, line)
        brush.rect(1, 1, w - 2, 1, bright)
        brush.rect(2, 2, w - 4, h - 4, hex("161a33"))
        brush.speckle(3, 3, w - 6, h - 6, {hex("232a4e"), hex("262d55"), hex("343c6b")}, 420)
        if titleH > 0 then
            brush.rect(2, 2, w - 4, titleH - 3, hex("1f2547"))
            brush.rect(2, titleH - 1, w - 4, 1, line)
            brush.rect(2, titleH, w - 4, 1, dark)
        end
        -- The jewels
        for _, corner in ipairs({{3, 3}, {w - 4, 3}, {3, h - 4}, {w - 4, h - 4}}) do
            for i = -3, 3 do
                for j = -3, 3 do
                    local far = math.abs(i) + math.abs(j)
                    if far <= 3 then
                        brush.dot(corner[1] + i, corner[2] + j, far == 3 and hex("3a2912") or far == 0 and hex("7fd6ff")
                            or far == 1 and hex("3a7fb0") or (i + j < 0 and bright or line))
                    end
                end
            end
        end
    end,
})


-- Dark slate inside a frame of carved blocks, with cyan runes in the title strip
Themes.add({
    name = "stone",
    title = "Rune stone",
    colors = {
        panel = hex("1b2227"), panelLight = hex("2b353b"), title = hex("4b565d"), edge = hex("66737b"),
        glow = hex("6fe3ea"), gold = hex("8fecf0"), text = hex("d5dde2"), textDim = hex("8595a0"),
        header = hex("6fe3ea"), good = hex("8fe08a"), bad = hex("ff7d74"), danger = hex("ff7d74"),
        magic = hex("6fe3ea"), titleText = hex("f1fafa"),
        button = hex("4a565e"), buttonHover = hex("5d6c75"), buttonPressed = hex("2c7079"), selected = hex("2c7079"),
        buttonEdge = hex("0f1417"), buttonLight = hex("93a6b0", 0.5), buttonText = hex("eef3f5"), buttonDim = hex("97a5ad"), cardHover = hex("34454d"),
        input = hex("11171a"), inputEdge = hex("4a575f"),
        slot = hex("2b353b"), slotDark = hex("0f1417"), slotLight = hex("4a575f"), slotHover = hex("6fe3ea"),
        slotSelected = hex("f1fafa"), hotbarSlot = hex("36444c"), label = hex("d5dde2", 0.35), stage = hex("12181c"),
        barBack = hex("0d1114", 0.9), barEdge = hex("7c8b94"),
        overlay = hex("1b2227"), banner = hex("a8f3f6"), bannerShadow = hex("1e5a63"), skyText = hex("d5dde2"),
    },
    frame = function(brush, w, h, titleH, random)
        local top = titleH > 0 and titleH or EDGE
        brush.rect(0, 0, w, h, hex("14191d"))
        local function block(x, y, bw, bh)
            local color = shade(hex("59656d"), 0.86 + random:random() * 0.22)
            brush.rect(x, y, bw, bh, color)
            brush.rect(x, y, bw, 1, shade(color, 1.3))
            brush.rect(x, y + bh - 1, bw, 1, shade(color, 0.66))
            brush.rect(x + bw - 1, y, 1, bh, shade(color, 0.76))
        end
        local function row(from, to, place)
            -- Blocks of uneven length side by side, a short last one joins the one before it
            local at = from
            while at < to do
                local size = random:random(18, 36)
                if to - at - size < 9 then
                    size = to - at
                end
                place(at, size - 1)
                at = at + size
            end
        end
        row(1, w, function(at, size) block(at, 1, size, top - 2) end)
        row(1, w, function(at, size) block(at, h - EDGE + 1, size, EDGE - 2) end)
        row(top, h - EDGE, function(at, size) block(1, at, EDGE - 2, size) end)
        row(top, h - EDGE, function(at, size) block(w - EDGE + 1, at, EDGE - 2, size) end)
        if titleH > 0 then
            brush.speckle(2, 2, w - 4, titleH - 4, {hex("66737b"), hex("4b565d")}, 26)
        end
        brush.rect(EDGE - 1, top - 1, w - EDGE * 2 + 2, h - top - EDGE + 2, hex("0d1114"))
        brush.rect(EDGE, top, w - EDGE * 2, h - top - EDGE, hex("1b2227"))
        brush.speckle(EDGE, top, w - EDGE * 2, h - top - EDGE, {hex("1f272d"), hex("182025")}, 24)
        -- A rune at both ends of the title: an arrow with a crossbar
        if titleH >= 12 and w > 90 then
            local rune = {{4, 0}, {4, 1}, {3, 2}, {4, 2}, {5, 2}, {2, 3}, {4, 3}, {6, 3}, {2, 4}, {4, 4}, {6, 4}, {1, 5},
                {2, 5}, {3, 5}, {4, 5}, {5, 5}, {6, 5}, {7, 5}, {4, 6}, {4, 7}}
            local y = math.floor(titleH / 2) - 4
            for _, x in ipairs({7, w - 16}) do
                for _, spot in ipairs(rune) do
                    brush.dot(x + spot[1], y + spot[2] + 1, hex("1e5a63"))
                end
                for _, spot in ipairs(rune) do
                    brush.dot(x + spot[1], y + spot[2], hex("6fe3ea"))
                end
            end
        end
    end,
})


-- Parchment in a stitched leather cover with brass corners, the only light one
Themes.add({
    name = "grimoire",
    title = "Old grimoire",
    light = true,
    colors = {
        panel = hex("e6cf9f"), panelLight = hex("d6b983"), title = hex("4b2a1a"), edge = hex("a3814f"),
        glow = hex("b03024"), gold = hex("8e2f22"), text = hex("4a2f1c"), textDim = hex("806040"),
        header = hex("8e2f22"), good = hex("3a6526"), bad = hex("b03024"), danger = hex("d8574a"),
        magic = hex("2c5c8a"), titleText = hex("f3d58a"),
        button = hex("6a3b25"), buttonHover = hex("85503a"), buttonPressed = hex("8e2f22"), selected = hex("8e2f22"),
        buttonEdge = hex("2b170e"), buttonLight = hex("c98a62", 0.5), buttonText = hex("f3dfb4"), buttonDim = hex("b08c68"), cardHover = hex("f0deb6"),
        input = hex("f1e0ba"), inputEdge = hex("a3814f"),
        slot = hex("cbab74"), slotDark = hex("98764a"), slotLight = hex("f3e2ba"), slotHover = hex("b03024"),
        slotSelected = hex("8e2f22"), hotbarSlot = hex("bb9558"), label = hex("4a2f1c", 0.55), stage = hex("2b1a12"),
        barBack = hex("22120b", 0.9), barEdge = hex("c8963a"),
        overlay = hex("4b2a1a"), banner = hex("f3d58a"), bannerShadow = hex("6a2a1c"), skyText = hex("f0dfba"),
    },
    frame = function(brush, w, h, titleH, random)
        local top = titleH > 0 and titleH or EDGE
        local thread = hex("a87945")
        brush.rect(0, 0, w, h, hex("22120b"))
        brush.rect(1, 1, w - 2, h - 2, hex("4b2a1a"))
        brush.speckle(1, 1, w - 2, h - 2, {hex("553222"), hex("432416")}, 14)
        brush.rect(1, 1, w - 2, 1, hex("6d4029"))
        for x = 9, w - 12, 6 do
            brush.rect(x, 2, 3, 1, thread)
            brush.rect(x, h - 3, 3, 1, thread)
        end
        brush.rect(EDGE - 1, top - 1, w - EDGE * 2 + 2, h - top - EDGE + 2, hex("8f6d43"))
        brush.rect(EDGE, top, w - EDGE * 2, h - top - EDGE, hex("e6cf9f"))
        brush.speckle(EDGE, top, w - EDGE * 2, h - top - EDGE, {hex("dfc592"), hex("ecd8ae"), hex("dcc08a")}, 22)
        for _, corner in ipairs({{0, 0, 1, 1}, {w - 1, 0, -1, 1}, {0, h - 1, 1, -1}, {w - 1, h - 1, -1, -1}}) do
            for i = 0, 6 do
                for j = 0, 6 - i do
                    brush.dot(corner[1] + corner[3] * i, corner[2] + corner[4] * j, i + j < 2 and hex("f0c65c")
                        or i + j == 6 and hex("7a5420") or hex("c8963a"))
                end
            end
        end
    end,
})


return Themes
