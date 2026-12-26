"""Draws alchemy(placeholder art, edit the pngs by hand after): tiles/cauldron.png and icons/potion<Kind><Version>.png in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math
from PIL import Image

ART = "assets/art32/"
LINE = (22, 20, 30)
IRON = [(38, 38, 52), (54, 55, 74), (76, 79, 102), (112, 117, 144)]
COPPER = [(96, 48, 28), (156, 86, 46), (206, 128, 76), (242, 178, 122)]
GLASS = [(92, 116, 140), (150, 180, 202), (232, 246, 252)]
CORK = [(104, 68, 40), (156, 108, 66), (196, 148, 98)]
GOLD = [(150, 100, 30), (232, 184, 72), (255, 232, 150)]
LIQUIDS = {"Healing": (235, 56, 72), "Mana": (84, 122, 255), "Leaping": (104, 220, 92), "NightSight": (184, 116, 255),
    "StoneSkin": (172, 166, 154), "Fury": (255, 140, 40)}


def shade(c, f):
    return tuple(max(0, min(255, int(v * f + (255 * (f - 1) * .25 if f > 1 else 0)))) for v in c)


def outline(im):
    src, px = im.copy().load(), im.load()
    for y in range(im.height):
        for x in range(im.width):
            if src[x, y][3] == 0 and any(0 <= x + a < im.width and 0 <= y + b < im.height and src[x + a, y + b][3] > 0
                                         for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                px[x, y] = LINE + (255,)


def cauldron():
    im = Image.new("RGBA", (32, 32))
    px = im.load()
    def put(x, y, c):
        px[x, y] = c + (255,)
    for y in range(13, 29):                             # The belly
        t = (y - 19) / 10
        half = 13.4 * math.sqrt(max(0, 1 - t * t)) if y > 19 else 12.2 + (y - 13) * .2
        for x in range(32):
            d = (x - 15.5) / half
            if abs(d) <= 1:
                put(x, y, IRON[max(0, min(3, int(2.9 - (d + .55) ** 2 * 1.7 - max(0, t) * 1.3)))])
    for x in (6, 7, 8, 23, 24, 25):                     # Feet
        for y in range(26, 31):
            put(x, y, IRON[1 if x in (6, 7, 23, 24) else 0])
    for y in range(7, 13):                              # The rim, open at the top
        half = 14 if y > 7 else 13
        for x in range(32):
            if abs(x - 15.5) <= half:
                inside = 8 <= y <= 11 and 8 <= x <= 23 and y > 8
                put(x, y, (30, 40, 56) if inside else COPPER[3 if y == 7 or x < 5 else 0 if y == 12 else 1 if x > 24 else 2])
    for x, y in ((15, 17), (16, 17), (14, 18), (17, 18), (13, 19), (18, 19), (14, 20), (17, 20), (15, 21), (16, 21), (15, 19), (16, 19),
                 (15, 23), (16, 23)):                   # A drop in copper
        put(x, y, COPPER[2 if x < 16 else 1])
    outline(im)
    im.save(ART + "tiles/cauldron.png")


SHAPES = {      # half width of the glass by row, from the neck down
    "": {8: 2, 9: 2, 10: 2, 11: 3, 12: 5, 13: 6, 14: 7, 15: 8, 16: 8, 17: 9, 18: 9, 19: 9, 20: 9, 21: 9, 22: 8, 23: 8, 24: 7, 25: 6, 26: 4},
    "Strong": {8: 2, 9: 2, 10: 3, 11: 5, 12: 7, 13: 8, 14: 9, 15: 9, 16: 9, 17: 9, 18: 8, 19: 8, 20: 7, 21: 6, 22: 5, 23: 4, 24: 4, 25: 5, 26: 6},
    "Lasting": {6: 2, 7: 2, 8: 2, 9: 2, 10: 3, 11: 4, 12: 5, 13: 5, 14: 5, 15: 5, 16: 5, 17: 5, 18: 5, 19: 5, 20: 5, 21: 5, 22: 5, 23: 5, 24: 5, 25: 5, 26: 4},
}


def potion(kind, version):
    im = Image.new("RGBA", (32, 32))
    px, c, rows = im.load(), LIQUIDS[kind], SHAPES[version]
    first, level = min(rows), 15 if version != "Lasting" else 12
    for y, half in rows.items():
        for x in range(16 - half, 16 + half):
            edge = x in (16 - half, 15 + half) or y == 26
            d = (x - 15.5) / half
            if edge:
                col = GLASS[1 if x < 16 else 0]
            elif y < level:
                col = shade(GLASS[0], .75)
            elif y == level:
                col = shade(c, 1.35)
            else:
                col = shade(c, 1.1 if d < -.2 else .88 if d < .45 else .66)
            px[x, y] = tuple(col) + (255,)
    for i in range(4):                                  # A glint
        y = level + 2 + i
        px[16 - rows[y] + 2, y] = GLASS[2] + (255,)
    for x, y in ((18, level + 4), (15, level + 7), (17, level + 8)):
        px[x, y] = shade(c, 1.5) + (255,)
    for y in range(first - 4, first):                   # The cork, a gold band under it for the better ones
        for x in range(13, 19):
            if y > first - 4 or 13 < x < 18:
                px[x, y] = CORK[2 if x < 15 else 1 if x < 17 else 0] + (255,)
    if version:
        for x in range(13, 19):
            px[x, first] = GOLD[2 if x < 15 else 1 if x < 17 else 0] + (255,)
    outline(im)
    im.save(ART + "icons/potion" + kind + version + ".png")


cauldron()
for kind in LIQUIDS:
    for version in SHAPES:
        potion(kind, version)
