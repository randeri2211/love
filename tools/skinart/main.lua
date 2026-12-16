-- Skin maker: draws every humanoid skin(the player, the apprentice mage, the skeleton and the zombies) into
-- assets/art16/skins and assets/art32/skins, laid out like animations/skinSheet, with the template sheet
-- Run from the game folder: lovec tools/skinart <full path of the game folder> [extra art folder ...]
-- Extra art folders(art32_selected, a theme) get them too, so a layout change reaches every set. Every folder gets
-- the same sheets, 64 pixels a tile(see Humanoid.PIXELS)
-- Each part is a smooth shape worked out per art pixel(u, v are a pixel's middle in layout pixels), so curves are
-- as round as the art allows, then edged inside with a dark outline

local GAME = arg[2]
local LAYOUT = assert(loadfile(GAME .. "/animations/skinSheet.lua"))()

local function hex(h)
    return {tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255}
end
local function shade(c, f)
    return {math.min(1, c[1] * f), math.min(1, c[2] * f), math.min(1, c[3] * f)}
end
local function clamp(x, a, b)
    return math.max(a, math.min(b, x))
end
local function lerp(a, b, t)
    return a + (b - a) * clamp(t, 0, 1)
end
local function round(c, dx, half)
    -- A round part lit from the front left: light on the left edge, darker on the right
    local t = dx / math.max(half, 0.01)
    return shade(c, t < -0.45 and 1.14 or t < 0.35 and 1 or 0.8)
end
local function spot(spots, u, v)
    -- The color of a spot(a list of {u, v, r, color}) covering u, v
    for _, s in ipairs(spots or {}) do
        if (u - s[1]) ^ 2 + (v - s[2]) ^ 2 <= s[3] ^ 2 then
            return s[4]
        end
    end
end


-- Skins: colors and touches. Any part can have spots(a list of {u, v, r, color} in that part's layout pixels)
local SKINS = {}

SKINS.player = {
    skin = hex("f2c49a"), hair = hex("6a3d1e"), eye = hex("1e1a2e"), mouth = hex("b0605a"),
    shirt = hex("7a2ab0"), belt = hex("5a3420"), buckle = hex("e8c24a"), pants = hex("33416e"), boots = hex("5a3420"),
    sleeve = hex("7a2ab0"), outline = hex("1a1424"),
}
SKINS.apprentice_mage = {
    skin = hex("f2c49a"), hair = hex("5a2c8e"), hood = true, eye = hex("1e1a2e"),
    shirt = hex("6a36a8"), robe = true, trim = hex("f0c240"), belt = hex("5a3420"), pants = hex("6a36a8"),
    boots = hex("4a2a18"), sleeve = hex("6a36a8"), outline = hex("1a1028"),
}
SKINS.skeleton = {
    bone = hex("e8e2cc"), boneDark = hex("b8ae92"), eye = hex("141018"), outline = hex("221c18"), skeleton = true,
}
local function zombie(t)
    local z = {
        skin = hex("8eb070"), hair = hex("4a6a3a"), eye = hex("e03a2a"), mouth = hex("3a1e1e"),
        shirt = hex("6e6658"), torn = true, belt = hex("3e3228"), pants = hex("4a4e5a"), boots = hex("2e2e34"),
        sleeve = hex("6e6658"), bare = true, outline = hex("161a14"),
    }
    for k, v in pairs(t or {}) do
        z[k] = v
    end
    return z
end
SKINS.zombie = zombie({spots = {head = {{2.5, 3.2, 0.6, hex("6a8a52")}, {4.5, 5.6, 0.5, hex("6a8a52")}},
    torso = {{5, 3, 0.7, hex("8eb070")}, {3, 6, 0.6, hex("5a5446")}}}})
SKINS.zombie_scorched = zombie({skin = hex("6e4a36"), hair = hex("2e1e16"), eye = hex("ffc040"), shirt = hex("4a3a30"),
    sleeve = hex("4a3a30"), spots = {head = {{2.6, 3.4, 0.5, hex("ff8a2a")}, {3.6, 5.6, 0.45, hex("ff8a2a")}},
    torso = {{5, 3, 0.55, hex("ff8a2a")}, {2.8, 6.2, 0.5, hex("ff8a2a")}}, forearm = {{1.5, 2, 0.5, hex("ff8a2a")}},
    leg = {{2.2, 4, 0.5, hex("ff8a2a")}}}})
SKINS.zombie_frostbitten = zombie({skin = hex("a8c6e0"), hair = hex("d6eaff"), eye = hex("5ae0ff"), shirt = hex("56647e"),
    sleeve = hex("56647e"), spots = {head = {{2.6, 3.0, 0.5, hex("f4fbff")}, {4.2, 5.4, 0.45, hex("f4fbff")}},
    torso = {{5.2, 3, 0.5, hex("a8c6e0")}, {3, 6.4, 0.5, hex("a8c6e0")}}, forearm = {{1.5, 2.4, 0.45, hex("f4fbff")}},
    leg = {{2.2, 5, 0.45, hex("a8c6e0")}}}})
SKINS.zombie_rotting = zombie({skin = hex("76a040"), hair = hex("4a5a28"), eye = hex("d8ff40"), mouth = hex("4a3a1a"),
    shirt = hex("5a5a34"), sleeve = hex("5a5a34"), spots = {head = {{2.6, 3.2, 0.55, hex("c8d440")}, {4.4, 5.8, 0.45, hex("c8d440")}},
    torso = {{5, 3, 0.6, hex("c8d440")}, {3, 6, 0.55, hex("76a040")}}, forearm = {{1.5, 2.2, 0.5, hex("c8d440")}},
    leg = {{2.2, 4.5, 0.5, hex("c8d440")}}}})


-- Parts: each returns the color of a pixel at u, v(layout pixels in the part, facing right) or nil when empty -----

local PART = {}

function PART.head(S, u, v)
    local dx, dy = u - 4, v - 4.1
    local nose = (v > 4.3 and v < 5.3) and 0.35 or 0
    local inside = (dx / (3.75 + (dx > 0 and nose or 0))) ^ 2 + (dy / 3.85) ^ 2 <= 1
    if S.hood then
        -- A hood: rounder and a little bigger than the head, open on the face
        inside = inside or ((dx / 3.95) ^ 2 + ((v - 4) / 4) ^ 2 <= 1 and u < 5)
    end
    if not inside then
        return nil
    end
    if S.skeleton then
        if (u - 5.9) ^ 2 + (v - 3.9) ^ 2 <= 1.05 then
            return S.eye                                -- The eye socket
        elseif u > 5.6 and v > 4.8 and v < 5.7 then
            return shade(S.bone, 0.45)                  -- The nose hole
        elseif v > 6.3 and u > 3.6 and math.floor(u * 2) % 2 == 0 then
            return S.boneDark                           -- Between the teeth
        end
        return round(v > 6.3 and S.boneDark or S.bone, dx, 3.8)
    end
    local s = spot(S.spots and S.spots.head, u, v)
    if (u - 6.1) ^ 2 + (v - 3.9) ^ 2 <= 0.36 then
        return S.eye
    elseif S.mouth and v > 5.9 and v < 6.4 and u > 5.7 and u < 7.1 then
        return S.mouth
    end
    local hair
    if S.hood then
        hair = u < 4.6 or v < 2.2 or v > 7.2
    else
        hair = v < 1.9 + clamp((u - 5) * 0.4, 0, 1) or (u < 3 and v < 5.4 - u * 0.3)
        if S.bare then
            hair = v < 1.6 and math.floor(u * 1.5) % 3 ~= 0   -- Thin, torn hair
        end
    end
    local c = hair and S.hair or s or S.skin
    return round(c, dx, 3.8)
end


function PART.torso(S, u, v)
    -- From the neck down: shoulders, a chest bulging to the front, a narrower waist, the hips
    local front = v < 4 and 3.85 or lerp(3.85, 3.1, (v - 4) / 3)
    if v > 7 then front = lerp(3.1, 3.5, (v - 7) / 2.5) end
    local back = v < 3 and 3.7 or lerp(3.7, 3.0, (v - 3) / 4)
    if v > 7 then back = lerp(3.0, 3.45, (v - 7) / 2.5) end
    local round_top = math.sqrt(clamp(v / 1.3, 0, 1))          -- Rounded shoulders
    if S.robe then
        front, back = math.max(front, lerp(3.2, 3.6, v / 11)), math.max(back, lerp(3.0, 3.6, v / 11))
    end
    local dx = u - 4
    if dx > front * round_top or -dx > back * round_top then
        return nil
    end
    local half = dx > 0 and front or back
    if S.skeleton then
        -- Spine down the back, ribs curving to the front, the pelvis at the bottom
        if dx < 0 and dx > -2 then
            return round(math.floor(v * 1.5) % 2 == 0 and S.bone or S.boneDark, dx, 1)
        elseif v > 1.2 and v < 7 and (v % 1.9) < 1.2 and dx < front - 0.3 then
            return round(S.bone, dx, half)
        elseif v > 8.6 and v < 10.8 then
            return round(S.bone, dx, half)
        end
        return nil
    end
    local c
    if S.robe then
        c = (math.abs(dx - 1.2) < 0.45 and S.trim) or (v > 7.6 and v < 8.4 and S.belt) or (v > 10.2 and S.trim) or S.shirt
    elseif v < 7.8 then
        c = spot(S.spots and S.spots.torso, u, v) or S.shirt
        if S.torn and v > 6.8 and math.floor(u * 1.6) % 2 == 0 then
            c = S.skin                                  -- A torn hem
        end
    elseif v < 8.7 then
        c = (S.buckle and dx > 1.6 and dx < 2.6) and S.buckle or S.belt
    else
        c = S.pants
    end
    return round(c, dx, half)
end


function PART.upperArm(S, u, v)
    -- A rounded shoulder, then a sleeve down to the elbow
    local dx = u - 1.5
    local half = S.skeleton and 0.95 or 1.35
    if v < 1.4 and dx * dx + (v - 1.4) ^ 2 > 1.35 ^ 2 then
        return nil
    elseif math.abs(dx) > half and not (S.skeleton and v < 1.6 and math.abs(dx) < 1.1) then
        return nil
    end
    if S.skeleton then
        return round(S.bone, dx, 1)
    end
    return round(S.sleeve, dx, half)
end


function PART.forearm(S, u, v)
    -- The sleeve to the wrist, then a hand rounded at the end
    local dx = u - 1.5
    if S.skeleton then
        if (v > 4.2 and dx * dx + (v - 5) ^ 2 <= 1.1) or (math.abs(dx) <= 0.9 and v < 5) or (v < 1 and math.abs(dx) < 1.3) then
            return round(S.bone, dx, 1)
        end
        return nil
    end
    local half = lerp(1.3, 1.1, v / 6)
    if v > 4.85 and dx * dx + (v - 4.85) ^ 2 > half ^ 2 then
        return nil
    elseif math.abs(dx) > half then
        return nil
    end
    local hand = v > (S.bare and 1.8 or 3.7)
    local c = hand and S.skin or S.sleeve
    c = spot(S.spots and S.spots.forearm, u, v) or c
    return round(c, dx, half)
end


function PART.leg(S, u, v)
    -- A thigh tapering to the ankle, then a foot pointing forward
    local dx = u - 2
    if S.skeleton then
        local bone = math.abs(dx) <= 0.95 and v < 11
        local knee = dx * dx + (v - 5.6) ^ 2 <= 1.6
        local foot = v > 10.4 and v < 11.9 and u > 1 and u < 3.9
        return (bone or knee or foot) and round(S.bone, dx, 1) or nil
    end
    local half = lerp(1.9, 1.35, v / 9.5)
    local boot = v > 9
    if v > 10.6 then
        -- The foot: from the heel to a round toe in front
        if u < 0.5 or u > 3.85 or (u > 3.2 and (u - 3.2) ^ 2 + (v - 11.25) ^ 2 > 0.65 ^ 2) then
            return nil
        end
        return round(S.boots, u - 2.3, 1.8)
    elseif math.abs(dx) > half then
        return nil
    end
    local c = boot and S.boots or S.pants
    if S.robe and v < 7.5 then
        c = v > 7 and S.trim or S.shirt                 -- The robe's hem over the leg
    end
    c = (not boot and spot(S.spots and S.spots.leg, u, v)) or c
    return round(c, dx, half)
end


local function template(part, u, v)
    -- The template: every part a plain grey shape, its pivot marked red(see SKINS.player for the outline)
    local c = PART[part](SKINS.player, u, v)
    return c and hex("d8dadf")
end


-- Armor -------------------------------------------------------------------------------------------------------------
-- Each material's pieces on one sheet(assets/art*/armor/<material>.png): a band per slot in the order of
-- Humanoid.ARMOR_ROWS(head, chest, legs, feet), each part's cell padded(see skinSheet's armor) so a piece can stand
-- out of the body. u, v stay the body part's own layout pixels, past its edges into the padding
-- Every material has its own shapes, not only its colors:
--   bone: a horned skull cap, a ribcage over the shirt, spiked shoulders, splints lashed to the legs, clawed boots
--   copper: a crested dome, scale mail with a sun disc, round pauldrons, smooth greaves, curled toes, green patina
--   iron: a pointed helm with a mail curtain, a ridged breastplate and mail skirt, stepped pauldrons, winged knees,
--         pointed sabatons

local ARMOR = {
    bone = {hi = hex("fbf7ea"), light = hex("e8e2cc"), mid = hex("c4bb9e"), dark = hex("8a7e62"),
        strap = hex("6a4a2a"), strapLight = hex("8e6a3e"), outline = hex("2a2218")},
    copper = {hi = hex("ffd0a0"), light = hex("e8945a"), mid = hex("c06a35"), dark = hex("8a4320"),
        patina = hex("5ab89a"), patinaDark = hex("3a8a70"), rivet = hex("ffe6c0"), outline = hex("2a1408")},
    iron = {hi = hex("f4f6fa"), light = hex("bcc0cc"), mid = hex("8e93a0"), dark = hex("5c606c"),
        mail = hex("6c707c"), mailHi = hex("a8acb8"), strap = hex("4a3424"), outline = hex("16181e")},
}

local function plate(A, dx, half)
    -- A rounded plate lit from the front left
    local t = dx / math.max(half, 0.01)
    return t < -0.55 and A.hi or t < -0.1 and A.light or t < 0.5 and A.mid or A.dark
end

local function seg(u, v, ax, ay, bx, by)
    -- Distance from u, v to the segment a-b, and how far along it(0 to 1) the nearest point is
    local dx, dy = bx - ax, by - ay
    local t = clamp(((u - ax) * dx + (v - ay) * dy) / (dx * dx + dy * dy), 0, 1)
    return math.sqrt((u - ax - t * dx) ^ 2 + (v - ay - t * dy) ^ 2), t
end

local function mail(A, u, v)
    -- Chain mail: a fine mesh of bright links, every other row of links in shadow
    local a, b = math.floor(u * 4), math.floor(v * 4)
    local c = (a + b) % 2 == 0 and A.mailHi or A.mail
    return b % 2 == 1 and shade(c, 0.85) or c
end


local function hash(x, y)
    -- A steady random number from 0 to 1 for a pixel, so the texture is the same every run
    local n = math.sin(x * 12.9898 + y * 78.233) * 43758.5453
    return n - math.floor(n)
end


-- Surface texture per material, worked out per art pixel(x, y on the sheet) on top of each piece's design
local TEXTURE = {
    bone = function(c, x, y)     -- Pitted bone: dark specks here and there
        return hash(x, y) < 0.08 and shade(c, 0.85) or c
    end,
    copper = function(c, x, y)   -- Hammered copper: small bright and dark dents
        local r = hash(math.floor(x / 2), math.floor(y / 2))
        return r < 0.1 and shade(c, 1.1) or r > 0.92 and shade(c, 0.9) or c
    end,
    iron = function(c, x, y)     -- Brushed iron: faint streaks along the plates
        return hash(0, y + math.floor(x / 6) * 3) < 0.25 and shade(c, 0.94) or c
    end,
}


local function same(a, b)
    return a ~= nil and b ~= nil and a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end


local function detailed(A, grid, w, h, x, y, texture)
    -- An armor pixel with its depth: a bright rim just inside a top or left edge, a shadow just inside a bottom or
    -- right one, a dark crease where one plate meets another below it, then the material's texture
    local c = grid[y * w + x]
    local function at(dx, dy)
        local nx, ny = x + dx, y + dy
        if nx < 0 or ny < 0 or nx >= w or ny >= h then return nil end
        return grid[ny * w + nx]
    end
    if A.mail and (same(c, A.mail) or same(c, A.mailHi) or same(c, shade(A.mail, 0.85))
        or same(c, shade(A.mailHi, 0.85))) then     -- Mail is already a texture
        return c
    end
    if not at(0, -2) or not at(-2, 0) then
        c = shade(c, 1.16)
    elseif not at(0, 2) or not at(2, 0) then
        c = shade(c, 0.82)
    end
    local above = at(0, -1)
    if above and not same(above, grid[y * w + x]) and (above[1] + above[2] + above[3]) > (c[1] + c[2] + c[3]) + 0.35 then
        c = shade(c, 0.75)
    end
    return texture(c, x, y)
end

local function torsoEdges(v, grow)
    -- The torso's front and back edge at v(see PART.torso), grow layout pixels further out
    local front = v < 4 and 3.85 or lerp(3.85, 3.1, (v - 4) / 3)
    if v > 7 then front = lerp(3.1, 3.5, (v - 7) / 2.5) end
    local back = v < 3 and 3.7 or lerp(3.7, 3.0, (v - 3) / 4)
    if v > 7 then back = lerp(3.0, 3.45, (v - 7) / 2.5) end
    return front + grow, back + grow
end

local function onTorso(u, v, grow, from, to)
    -- dx and the edge's half width when u, v is on the torso grown by grow between from and to, nil otherwise
    if v < from or v > to then return nil end
    local front, back = torsoEdges(v, grow)
    local top = math.sqrt(clamp(v / 1.2, 0, 1))
    local dx = u - 4
    if dx > front * top or -dx > back * top then return nil end
    return dx, dx > 0 and front or back
end

local function onLeg(u, v, grow, from, to)
    -- The same for a leg(see PART.leg)
    if v < from or v > to then return nil end
    local dx = u - 2
    local half = lerp(1.9, 1.35, v / 9.5) + grow
    if math.abs(dx) > half then return nil end
    return dx, half
end

local DESIGN = {bone = {}, copper = {}, iron = {}}

-- Bone -----------------------------------------------------------------------------------------------------------------

function DESIGN.bone.head(A, part, u, v)
    if part ~= "head" then return nil end
    -- Two horns curving up and back from the crown
    for _, h in ipairs({{3.4, 0.6, 2.2, -1.4, 0.6}, {1.7, 1.4, 0.1, -0.6, 0.55}}) do
        local d, t = seg(u, v, h[1], h[2], h[3], h[4])
        if d < h[5] * (1 - t * 0.6) then
            return t > 0.75 and A.mid or plate(A, u - h[1], 1)
        end
    end
    local dx, dy = u - 4, v - 4
    if (dx / 4.05) ^ 2 + (dy / 4.05) ^ 2 > 1 then return nil end
    if v > 3.1 and u > 3.4 then return nil end                     -- The face
    if v > 2.3 and u > 3.4 then
        return (math.floor(u * 2) % 2 == 0) and A.dark or A.light  -- A row of teeth over the brow
    elseif (u - 5.4) ^ 2 + (v - 1.4) ^ 2 < 0.45 then
        return A.outline                                            -- The skull's eye hole
    end
    return plate(A, dx, 4)
end

function DESIGN.bone.chest(A, part, u, v)
    if part == "upperArm" then
        -- A bone pauldron with two claws up
        for _, c in ipairs({{0.6, 0.9, -0.3, -1.6}, {2, 0.6, 2.4, -1.4}}) do
            local d, t = seg(u, v, c[1], c[2], c[3], c[4])
            if d < 0.55 * (1 - t * 0.7) then return plate(A, u - 1.5, 1.5) end
        end
        local dx = u - 1.5
        if v > 3 or dx * dx + (v - 1.7) ^ 2 > 1.65 ^ 2 then return nil end
        if v > 2.4 then return A.strap end
        return plate(A, dx, 1.6)
    elseif part ~= "torso" then
        return nil
    end
    -- A ribcage over the shirt: a breastbone down the front, ribs curving from the back, the shirt between them
    local dx, half = onTorso(u, v, 0.15, 0.4, 8.6)
    if dx == nil then return nil end
    if v > 7.6 then return A.strap end                             -- A leather belt holding it
    if dx > 1.4 and dx < 2.6 and v > 1 then return plate(A, dx, half) end      -- The breastbone
    if (v % 1.8) < 1.1 and v > 0.9 then return plate(A, dx, half) end          -- A rib
    if v < 1 and math.abs(dx) > 1.6 then return A.mid end          -- Over the shoulders
    return nil
end

function DESIGN.bone.legs(A, part, u, v)
    if part == "torso" then
        -- Bone plates hanging from the belt over the hips
        local dx, half = onTorso(u, v, 0.2, 8.6, 11)
        if dx == nil or (math.floor(u * 0.9) % 2 == 1 and v > 9.6) then return nil end
        return plate(A, dx, half)
    elseif part ~= "leg" then
        return nil
    end
    -- Splints lashed to the thigh and shin, a kneecap with a spike forward
    local d, t = seg(u, v, 3.2, 5.4, 4.6, 5.0)
    if d < 0.45 * (1 - t * 0.6) then return A.light end
    if (u - 2.5) ^ 2 + (v - 5.5) ^ 2 < 1.05 ^ 2 then return plate(A, u - 2.5, 1) end
    local dx, half = onLeg(u, v, 0.1, 0, 9)
    if dx == nil then return nil end
    if math.abs((v % 2.4) - 1.9) < 0.3 then return A.strap end
    if dx > -half * 0.1 and dx < half * 0.3 then return nil end   -- The leg between the splints
    return plate(A, dx, half)
end

function DESIGN.bone.feet(A, part, u, v)
    if part ~= "leg" or v > 12 then return nil end      -- Nothing under the sole
    -- Wrapped boots, claws over the toes and a spur at the heel
    for _, c in ipairs({{3.4, 11, 4.8, 11.5}, {3.2, 11.5, 4.6, 12.1}, {0.5, 11, -0.8, 11.6}}) do
        local d, t = seg(u, v, c[1], c[2], c[3], c[4])
        if d < 0.42 * (1 - t * 0.6) then return A.light end
    end
    if v > 10.5 then
        if u < 0.3 or u > 3.9 or (u > 3.1 and (u - 3.1) ^ 2 + (v - 11.2) ^ 2 > 0.8 ^ 2) then return nil end
        if v > 11.5 then return A.dark end
        return math.floor(u * 1.5) % 2 == 0 and A.strap or A.strapLight
    end
    local dx = u - 2
    if v < 8.6 or math.abs(dx) > 1.65 then return nil end
    return (math.floor(v * 2) % 2 == 0) and A.strap or A.strapLight     -- Wrapped leather
end

-- Copper ---------------------------------------------------------------------------------------------------------------

function DESIGN.copper.head(A, part, u, v)
    if part ~= "head" then return nil end
    -- A fin crest from the brow over the crown to the back
    local d, t = seg(u, v, 5.6, 0.3, 0.8, 0.6)
    local crest = v < 0.8 and v > -1.6 + math.sin(t * math.pi) * -0.2 and d < 1.5 and v > 0.4 - math.sin(t * math.pi) * 1.8
    if crest then return v < -0.6 and A.hi or A.light end
    local dx, dy = u - 4, v - 4
    if (dx / 4.05) ^ 2 + (dy / 4.05) ^ 2 > 1 then return nil end
    if v > 3 and u > 3.6 then return nil end
    if v > 2.3 and u > 2.6 then
        return math.floor(u * 1.4) % 2 == 0 and A.rivet or A.mid   -- A riveted band
    end
    if (u - 1.6) ^ 2 + (v - 2.2) ^ 2 < 0.5 or (u - 3) ^ 2 + (v - 1.3) ^ 2 < 0.3 then
        return A.patina                                            -- Green patina
    end
    return plate(A, dx, 4)
end

function DESIGN.copper.chest(A, part, u, v)
    if part == "upperArm" then
        -- A big round pauldron, wider than the arm
        local dx = u - 1.5
        if dx * dx + (v - 1.5) ^ 2 > 2.2 ^ 2 or v > 3.2 then return nil end
        if v > 2.6 then return A.dark end
        if (u - 0.6) ^ 2 + (v - 0.9) ^ 2 < 0.25 then return A.patina end
        return plate(A, dx, 2.2)
    elseif part ~= "torso" then
        return nil
    end
    -- Scale mail to the belt, a sun disc on the chest
    local dx, half = onTorso(u, v, 0.15, 0.4, 9.2)
    if dx == nil then return nil end
    if v < 1.1 and math.abs(dx) < 1.6 then return nil end
    local disc = (u - 5.6) ^ 2 + (v - 3.6) ^ 2
    if disc < 0.35 then return A.patina elseif disc < 1.5 then return A.hi end
    if v > 8.4 then return A.dark end
    local row = math.floor(v / 1.1)
    local su = (u + (row % 2) * 0.6) % 1.2
    if (v % 1.1) > 0.75 and math.abs(su - 0.6) < 0.4 then return A.dark end   -- The bottom of a scale
    return plate(A, dx, half)
end

function DESIGN.copper.legs(A, part, u, v)
    if part == "torso" then
        -- A flared scale skirt over the hips
        local dx, half = onTorso(u, v, 0.35 + (v - 9) * 0.15, 9, 11.4)
        if dx == nil then return nil end
        if (v % 1.1) > 0.75 and math.abs(((u + math.floor(v / 1.1) % 2 * 0.6) % 1.2) - 0.6) < 0.4 then return A.dark end
        return plate(A, dx, half)
    elseif part ~= "leg" then
        return nil
    end
    -- Smooth greaves with an engraved line and a round knee disc
    local knee = (u - 2.4) ^ 2 + (v - 5.4) ^ 2
    if knee < 0.3 then return A.patina elseif knee < 1.3 then return A.hi end
    local dx, half = onLeg(u, v, 0.12, 0, 9)
    if dx == nil then return nil end
    if math.abs(dx + 0.3) < 0.2 and v > 1 and v < 8.5 and math.abs(v - 5.4) > 1.3 then return A.dark end
    if v < 0.6 then return A.dark end
    return plate(A, dx, half)
end

function DESIGN.copper.feet(A, part, u, v)
    if part ~= "leg" or v > 12 then return nil end      -- Nothing under the sole
    -- Smooth boots whose toes curl up
    local d = seg(u, v, 3.6, 11.2, 4.7, 10.2)
    if d < 0.5 then return A.light end
    if (u - 4.9) ^ 2 + (v - 10) ^ 2 < 0.35 then return A.hi end
    if v > 10.5 then
        if u < 0.4 or u > 3.95 then return nil end
        if v > 11.5 then return A.dark end
        return plate(A, u - 2.3, 1.8)
    end
    local dx = u - 2
    if v < 8.4 or math.abs(dx) > 1.6 then return nil end
    if v < 9 then return A.patina end                              -- A green cuff
    return plate(A, dx, 1.6)
end

-- Iron -----------------------------------------------------------------------------------------------------------------

function DESIGN.iron.head(A, part, u, v)
    if part ~= "head" then return nil end
    -- A helm rising to a point at the top, a mail curtain over the back of the neck, cheek guards
    if u < 4.2 and v > 4.2 and v < 9.6 and u > -0.2 + (v - 4.2) * 0.1 then
        return mail(A, u, v)
    end
    local dx = u - 4
    local top = 0.2 - math.max(0, 1.8 - math.abs(u - 3.2) * 1.1)     -- The point
    local dy = v - 4
    local inside = (dx / 4.05) ^ 2 + (dy / 4.05) ^ 2 <= 1 or (v >= top and v < 2 and math.abs(u - 3.2) < 1.6)
    if not inside then return nil end
    if v > 3 and u > 4.6 then return nil end                       -- The face, between the cheek guards
    if v > 2.3 and v < 3 then return A.hi end                      -- A bright rim
    if math.abs(u - 3.2) < 0.3 and v < 2.3 then return A.hi end    -- A ridge up to the point
    return plate(A, dx, 4)
end

function DESIGN.iron.chest(A, part, u, v)
    if part == "upperArm" then
        -- Stepped pauldrons: three plates, each a little wider and lower
        for i, step in ipairs({{0.2, 1.7, 1.6}, {1.3, 2.9, 1.85}, {2.4, 4, 2.1}}) do
            local dx = u - 1.5
            if v >= step[1] - 0.6 and v < step[2] and math.abs(dx) < step[3] and (v > step[1] or dx * dx + (v - step[1]) ^ 2 < step[3] ^ 2) then
                if v > step[2] - 0.45 then return A.hi end         -- Each plate's bright edge
                return plate(A, dx, step[3])
            end
        end
        return nil
    elseif part ~= "torso" then
        return nil
    end
    -- A ridged breastplate with lames over the belly
    local dx, half = onTorso(u, v, 0.15, 0.4, 8.8)
    if dx == nil then return nil end
    if v < 1.1 and math.abs(dx) < 1.6 then return nil end
    if math.abs(dx - 1.7) < 0.25 and v < 5 then return A.hi end    -- The ridge down the front
    if math.abs(v - 5.4) < 0.25 or math.abs(v - 6.7) < 0.25 or math.abs(v - 8) < 0.25 then return A.dark end
    return plate(A, dx, half)
end

function DESIGN.iron.legs(A, part, u, v)
    if part == "torso" then
        -- A mail skirt flaring over the hips
        local dx = onTorso(u, v, 0.3 + (v - 8.6) * 0.2, 8.6, 11.6)
        if dx == nil then return nil end
        if v > 11.1 then return A.dark end
        return mail(A, u, v)
    elseif part ~= "leg" then
        return nil
    end
    -- Plated legs in lames, a knee with a wing sticking out forward
    local d, t = seg(u, v, 3.1, 5.6, 4.8, 4.8)
    if d < 0.55 * (1 - t * 0.5) then return A.light end
    if (u - 2.4) ^ 2 + (v - 5.4) ^ 2 < 1.15 ^ 2 then return plate(A, u - 2.4, 1.1) end
    local dx, half = onLeg(u, v, 0.12, 0, 9)
    if dx == nil then return nil end
    if math.abs(v - 2.6) < 0.22 or math.abs(v - 7.6) < 0.22 then return A.dark end
    return plate(A, dx, half)
end

function DESIGN.iron.feet(A, part, u, v)
    if part ~= "leg" or v > 12 then return nil end      -- Nothing under the sole
    -- Pointed sabatons in lames
    if v > 10.4 and v < 11.9 and u > 3.6 and (v - 11.4) / (5.2 - u) < 1.1 and (11.4 - v) / (5.2 - u) < 0.6 and u < 5.2 then
        return A.mid                                               -- The point
    end
    if v > 10.5 then
        if u < 0.4 or u > 3.95 then return nil end
        if v > 11.5 then return A.dark end
        if math.abs(u - 2.6) < 0.2 or math.abs(u - 3.4) < 0.2 then return A.dark end
        return plate(A, u - 2.3, 1.8)
    end
    local dx = u - 2
    if v < 8.4 or math.abs(dx) > 1.65 then return nil end
    if math.abs(v - 9.4) < 0.2 then return A.dark end
    return plate(A, dx, 1.65)
end


-- Drawing ------------------------------------------------------------------------------------------------------------

local function draw(skin, k, armor)
    -- A skin's sheet at k art pixels a layout pixel, or with armor(a material in ARMOR) that material's armor sheet,
    -- a cell for every part a slot covers(see skinSheet's armor)
    local jobs = {}     -- {part, cell, slot}
    if armor then
        for _, c in ipairs(LAYOUT.armor.cells) do
            table.insert(jobs, {c.part, c, c.slot})
        end
    else
        for part, p in pairs(LAYOUT) do
            if type(p) == "table" and p.pivot ~= nil then
                table.insert(jobs, {part, p})
            end
        end
    end
    local cells = armor and LAYOUT.armor or LAYOUT
    local pad = armor and LAYOUT.armor.pad or 0
    local data = love.image.newImageData(cells.size[1] * k, cells.size[2] * k)
    local S = SKINS[skin]
    local band = 0
    for _, job in ipairs(jobs) do
        local part, p, slot = job[1], job[2], job[3]
        do
            local w, h = p.w * k, p.h * k
            local grid = {}
            for y = 0, h - 1 do
                for x = 0, w - 1 do
                    local u, v = (x + 0.5) / k - pad, (y + 0.5) / k - pad
                    if armor then
                        local A, design = ARMOR[armor], DESIGN[armor]
                        local c = design[slot](A, part, u, v)
                        if c == nil and slot == "chest" and part == "torso" then
                            c = design.legs(A, "torso", u, v)       -- The chestplate covers the hips too
                        end
                        grid[y * w + x] = c
                    else
                        grid[y * w + x] = S and PART[part](S, u, v) or (not S and template(part, u, v)) or nil
                    end
                end
            end
            if armor then
                local out = {}
                for y = 0, h - 1 do
                    for x = 0, w - 1 do
                        if grid[y * w + x] then
                            out[y * w + x] = detailed(ARMOR[armor], grid, w, h, x, y, TEXTURE[armor])
                        end
                    end
                end
                grid = out
            end
            local edge = armor and ARMOR[armor].outline or S and S.outline or hex("5a5d68")
            for y = 0, h - 1 do
                for x = 0, w - 1 do
                    local c = grid[y * w + x]
                    if c ~= nil then
                        -- Edged inside: a pixel next to an empty one, or the cell's side, is the outline
                        local open = x == 0 or y == 0 or x == w - 1 or y == h - 1 or not grid[y * w + x - 1]
                            or not grid[y * w + x + 1] or not grid[(y - 1) * w + x] or not grid[(y + 1) * w + x]
                        -- A part's joint end is left open, it goes under the part it joins
                        local joint = not armor and ((part == "torso" and y == 0) or (part == "leg" and y == 0)
                            or (part == "forearm" and y == 0) or (part == "upperArm" and y == h - 1))
                        if open and not (joint and x > 0 and x < w - 1 and grid[y * w + x - 1] and grid[y * w + x + 1]) then
                            c = edge
                        end
                        data:setPixel(p.x * k + x, band + p.y * k + y, c[1], c[2], c[3], 1)
                    end
                end
            end
            if not S and not armor then
                -- The pivot, marked red
                local px, py = math.floor(p.pivot[1] * k), math.floor(p.pivot[2] * k)
                px, py = math.min(px, w - 1), math.min(py, h - 1)
                data:setPixel(p.x * k + px, p.y * k + py, 1, 0, 0, 1)
            end
        end
    end
    return data
end


local function write(path, data)
    local f = assert(io.open(path, "wb"))
    f:write(data:encode("png"):getString())
    f:close()
end


-- Sheets edited by hand after they were drawn here: kept, never redrawn. The edit is read from the selected art
-- and copied to every folder, made bigger by whole pixels if it was painted at a smaller size. Paths are under
-- the art folder, without .png
local HAND_EDITED = {"skins/player", "armor/bone", "armor/copper", "armor/iron"}
local K = 4     -- Sheet pixels for every pixel of the 16 pixel layout, skins are 64 to a tile(see Humanoid.PIXELS)


local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return love.image.newImageData(love.filesystem.newFileData(data, "sheet.png"))
end


local function enlarged(image, width)
    -- The hand edited sheet at width pixels, each of its pixels a square of them
    local n = width / image:getWidth()
    if n == 1 then return image end
    local out = love.image.newImageData(width, image:getHeight() * n)
    out:mapPixel(function(x, y)
        return image:getPixel(math.floor(x / n), math.floor(y / n))
    end)
    return out
end


local function eachCell(f)
    -- f(slot, part, skin cell, armor cell) for every cell of an armor sheet
    for _, a in ipairs(LAYOUT.armor.cells) do
        f(a.slot, a.part, LAYOUT[a.part], a)
    end
end


local function armorTemplate(skin)
    -- A guide to paint armor over: every cell of an armor sheet with the skin faded into it, where the body sits under
    -- the armor, and the joint marked red. Outside the body is the room a piece can stand out into
    local pad = LAYOUT.armor.pad * K
    local data = love.image.newImageData(LAYOUT.armor.size[1] * K, LAYOUT.armor.size[2] * K)
    do
        eachCell(function(slot, part, p, a)
            local top = a.y * K
            for y = 0, a.h * K - 1 do      -- The whole cell, faintly, so its edges show
                for x = 0, a.w * K - 1 do
                    data:setPixel(a.x * K + x, top + y, 0.35, 0.37, 0.45, 0.25)
                end
            end
            for y = 0, p.h * K - 1 do
                for x = 0, p.w * K - 1 do
                    local r, g, b, alpha = skin:getPixel(p.x * K + x, p.y * K + y)
                    if alpha > 0 then
                        data:setPixel(a.x * K + pad + x, top + pad + y, r, g, b, 0.45)
                    end
                end
            end
            data:setPixel(a.x * K + math.floor(a.pivot[1] * K), top + math.min(math.floor(a.pivot[2] * K), a.h * K - 1),
                1, 0, 0, 1)
        end)
    end
    return data
end


function love.load()
    local folders = {GAME .. "/assets/art16/", GAME .. "/assets/art32/"}
    for i = 3, #arg do
        table.insert(folders, GAME .. "/assets/" .. arg[i] .. "/")
    end
    local edited = {}
    for _, name in ipairs(HAND_EDITED) do
        local image = read(GAME .. "/assets/art32_selected/" .. name .. ".png")
        local width = (name:match("^armor/") and LAYOUT.armor.size[1] or LAYOUT.size[1]) * K
        edited[name] = image and enlarged(image, width)
    end
    local names = {"humanoid_template"}
    for name in pairs(SKINS) do
        table.insert(names, name)
    end
    for _, folder in ipairs(folders) do
        for _, name in ipairs(names) do
            local path = folder .. "skins/" .. name .. ".png"
            write(path, edited["skins/" .. name] or draw(name ~= "humanoid_template" and name or nil, K))
        end
        for material in pairs(ARMOR) do
            write(folder .. "armor/" .. material .. ".png", edited["armor/" .. material] or draw(nil, K, material))
        end
        if folder:match("art32_selected/$") then
            -- The guide to paint armor over, only where sheets are painted
            write(folder .. "armor/armor_template.png", armorTemplate(edited["skins/player"] or draw("player", K)))
        end
        print("Wrote the skins and the armor into " .. folder)
    end
    love.event.quit()
end
