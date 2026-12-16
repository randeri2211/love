-- Skin sheet layout, the same for every humanoid skin(humanoid_template.png in the art folder shows it), pure data so
-- the skin maker(tools/skinart) can read it too
-- Written at the 16 pixel layout(Humanoid makes it Humanoid.UNIT times bigger, skin sheets are 64 pixels a tile, so
-- 92 x 48). Parts are drawn upright facing right, pivot is the joint the part turns around
-- A slim body: a head a quarter of its height, a torso tapering to the waist, long legs ending in a foot
local SHEET = {
    head = {x = 0, y = 0, w = 8, h = 8, pivot = {4, 8}},          -- Neck at the bottom
    torso = {x = 8, y = 0, w = 8, h = 11, pivot = {4, 0}},        -- Hangs from the neck
    -- The arm, cut at the elbow: the upper arm hangs from the shoulder, the forearm from the elbow
    upperArm = {x = 16, y = 0, w = 3, h = 6, pivot = {1.5, 1}},   -- Shoulder at the top
    forearm = {x = 16, y = 6, w = 3, h = 6, pivot = {1.5, 0}},    -- Elbow at the top
    leg = {x = 19, y = 0, w = 4, h = 12, pivot = {2, 0}},         -- Hip at the top
    size = {23, 12},
}

-- Armor sheets(assets/art*/armor/<material>.png) have each part's cell PAD layout pixels bigger on every side, so a
-- piece can stand out of the body(a crest, a spiked shoulder, a pointed toe), the parts side by side, a band a slot
local PAD = 2
-- Armor sheets(see Humanoid.ARMOR_COVERS) hold only the cells a slot uses, side by side in this order, each a body
-- part's cell PAD layout pixels bigger on every side(the same pivot), so a piece can stand out of the body
local ARMOR_CELLS = {{"head", "head"}, {"chest", "torso"}, {"chest", "upperArm"}, {"legs", "leg"}, {"feet", "leg"}}
local armor = {pad = PAD, cells = {}}
local x, tallest = 0, 0
for _, cell in ipairs(ARMOR_CELLS) do
    local slot, part = cell[1], cell[2]
    local p = SHEET[part]
    local c = {slot = slot, part = part, x = x, y = 0, w = p.w + 2 * PAD, h = p.h + 2 * PAD,
        pivot = {p.pivot[1] + PAD, p.pivot[2] + PAD}}
    table.insert(armor.cells, c)
    armor[slot] = armor[slot] or {}
    armor[slot][part] = c
    x = x + c.w
    tallest = math.max(tallest, c.h)
end
armor.size = {x, tallest}
SHEET.armor = armor
return SHEET
