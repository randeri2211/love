# Preview of the wand cores set into the rods, without opening the game: rerun it after editing a core in LibreSprite
# Cores are assets/art32/tools/<Name>Core.png(14x14, read by the game over the tools sheet, see ToolLook ownSprites),
# the rods come from the storybook art's tools.png. Each core is drawn big with the circle the rod's hole shows, then
# set into every wand and a staff the way the game does it(the core behind the rod, a hole and a shadowed rim cut)
# Run from the game folder: python tools/partart/coreGuide.py   (writes tools/artgen/out/core_templates/guide.png)
import math, os, sys
from PIL import Image, ImageDraw

GAME = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CORES = ["WoodenCore", "CopperCore", "IronCore", "GoldCore", "SlimeCore"]
SHEET = os.path.join(GAME, "assets", "art32_storybook_twilight_a", "tools.png")
LAYOUT = os.path.join(GAME, "tools", "partart", "layout.txt")
OUT = os.path.join(GAME, "tools", "artgen", "out", "core_templates", "guide.png")
# Where each rod's cores sit, in its own sprite pixels(animations/toolSprites: the core socket along the rod's line,
# times DETAIL 2). Update these if a rod's shape there changes
SOCKETS = {
    "OakRod": [(52, 9)], "PineRod": [(52, 11)], "CactusRod": [(52, 11)], "UnicornHornRod": [(52, 11)],
    "LargeOakRod": [(104, 15), (120, 15)],
}
HOLE, RIM, CORE = 1.5, 1.5, 14      # As ToolLook.HOLE and RIM, the core size
RADIUS = CORE / 2 - HOLE
BG = (34, 30, 52, 255)


def layout():
    places = {}
    for line in open(LAYOUT):
        p = line.split()
        places[p[0]] = tuple(int(v) for v in p[1:5])
    return places


def core(name):
    own = os.path.join(GAME, "assets", "art32", "tools", name + ".png")
    if os.path.exists(own):
        return Image.open(own).convert("RGBA").crop((0, 0, CORE, CORE))
    x, y, w, h = layout()[name]
    return Image.open(SHEET).convert("RGBA").crop((x, y, x + w, y + h))


def set_in(rod_name, core_img):
    x, y, w, h = layout()[rod_name]
    rod = Image.open(SHEET).convert("RGBA").crop((x, y, x + w, y + h))
    px = rod.load()
    out = Image.new("RGBA", rod.size, (0, 0, 0, 0))
    for cx, cy in SOCKETS[rod_name]:
        out.alpha_composite(core_img, (round(cx - CORE / 2), round(cy - CORE / 2)))
        for yy in range(h):
            for xx in range(w):
                d = math.hypot(xx + 0.5 - cx, yy + 0.5 - cy)
                r, g, b, a = px[xx, yy]
                if d < RADIUS:
                    px[xx, yy] = (0, 0, 0, 0)
                elif d < RADIUS + RIM and a > 0:
                    px[xx, yy] = (int(r * 0.45), int(g * 0.45), int(b * 0.45), a)
    out.alpha_composite(rod)
    return out


def big(im, s):
    return im.resize((im.width * s, im.height * s), Image.NEAREST)


rows = []
for name in CORES:
    c = core(name)
    row = Image.new("RGBA", (1500, 150), BG)
    draw = ImageDraw.Draw(row)
    draw.text((8, 4), name, fill=(230, 225, 245, 255))
    b = big(c, 9)
    row.alpha_composite(b, (8, 18))
    # The part the hole shows
    m = 9 * CORE / 2
    draw.ellipse((8 + m - 9 * RADIUS, 18 + m - 9 * RADIUS, 8 + m + 9 * RADIUS, 18 + m + 9 * RADIUS), outline=(120, 230, 255, 255))
    x = 150
    for rod in ["OakRod", "PineRod", "CactusRod", "UnicornHornRod"]:
        row.alpha_composite(big(set_in(rod, c), 4), (x, 30))
        x += 64 * 4 + 12
    row.alpha_composite(big(set_in("LargeOakRod", c), 2), (x - 40, 45))
    rows.append(row)

sheet = Image.new("RGBA", (1500, 150 * len(rows)), BG)
for i, row in enumerate(rows):
    sheet.alpha_composite(row, (0, i * 150))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
sheet.save(OUT)
print(OUT)
