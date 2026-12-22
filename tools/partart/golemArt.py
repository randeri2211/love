"""Draws the Magma Golem's sheet and the tiles of its lair(placeholder art, edit the pngs by hand after):
creatures/magmaGolem.png, tiles/lairBasalt.png and tiles/magma.png in assets/art32. Running it again overwrites them.
Run it from the project folder with a Python that has Pillow."""
import math, os, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
CELL, GAP = 128, 2          # 64 at the 16 pixel layout, a pixel between cells
ROCK = [(38, 33, 44), (56, 49, 62), (78, 68, 82), (104, 92, 106)]
GLOW = [(150, 38, 14), (236, 96, 22), (255, 178, 64), (255, 236, 150)]
OUTLINE = (20, 16, 24)


def boulder(img, cx, cy, rx, ry, seed, open_=0):
    """A faceted rock lit from the top left, open_ is how wide its cracks glow"""
    rnd = random.Random(seed)
    n = 9
    pts = [(cx + math.cos(a) * rx * k, cy + math.sin(a) * ry * k)
           for a, k in ((i / n * math.tau + rnd.uniform(-.15, .15), rnd.uniform(.86, 1.05)) for i in range(n))]
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    facets = [(rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-.22, .22)) for _ in range(7)]
    px, m = img.load(), mask.load()
    inside = lambda x, y: 0 <= x < img.width and 0 <= y < img.height and m[x, y] > 0
    for y in range(int(cy - ry * 1.1), int(cy + ry * 1.1) + 1):
        for x in range(int(cx - rx * 1.1), int(cx + rx * 1.1) + 1):
            if not inside(x, y):
                continue
            if not (inside(x - 1, y) and inside(x + 1, y) and inside(x, y - 1) and inside(x, y + 1)):
                px[x, y] = OUTLINE + (255,)
                continue
            u, v = (x - cx) / rx, (y - cy) / ry
            near = sorted(((u - a) ** 2 + (v - b) ** 2, t) for a, b, t in facets)
            shade = .5 - .3 * u - .45 * v + near[0][1] + rnd.uniform(-.06, .06)
            px[x, y] = ROCK[max(0, min(3, int(shade * 4)))] + (255,)
            edge = near[1][0] - near[0][0]
            if open_ and edge < .05 * open_:
                heat = 1 - edge / (.05 * open_)
                px[x, y] = GLOW[min(3, int(heat * (2 + open_ * .5)))] + (255,)


def golem(frame):
    img = Image.new("RGBA", (CELL, CELL))
    hot = {"cracked": 3, "erupt": 2, "raise": 1.5, "slam": 1.5, "throw": 1.5}.get(frame, 1)
    low = 7 if frame in ("slam", "cracked") else 0
    stride = {"walkA": 7, "walkB": -7}.get(frame, 0)
    back, front = {
        "raise": ((44, 22), (86, 20)), "slam": ((40, 112), (98, 112)), "throw": ((40, 74), (88, 18)),
        "erupt": ((26, 62), (102, 62)), "cracked": ((34, 104), (92, 106)),
        "walkA": ((40, 90), (84, 86)), "walkB": ((46, 86), (92, 90))}.get(frame, ((40, 90), (90, 90)))
    shoulder_b, shoulder_f = (42, 56 + low), (86, 56 + low)

    def arm(a, b, seed):
        boulder(img, a[0], a[1], 12, 12, seed)
        boulder(img, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 9, 9, seed + 1, hot * .6)
        boulder(img, b[0], b[1], 14, 13, seed + 2, hot * .6)
    arm(shoulder_b, back, 11)
    boulder(img, 50 - stride, 114, 12, 13, 21, hot * .4)
    boulder(img, 78 + stride, 114, 13, 13, 22, hot * .4)
    boulder(img, 64, 70 + low, 27, 27, 5, hot)
    if frame == "cracked":                                # The core shows
        d = ImageDraw.Draw(img)
        for r, c in ((13, GLOW[0]), (11, GLOW[1]), (8, GLOW[2]), (4, GLOW[3])):
            d.ellipse((68 - r, 74 - r, 68 + r, 74 + r), fill=c + (255,))
    boulder(img, 70, 38 + low, 14, 12, 7)
    d = ImageDraw.Draw(img)
    for ex in (71, 78):
        d.rectangle((ex, 36 + low, ex + 3, 38 + low), fill=GLOW[2] + (255,))
        d.rectangle((ex + 1, 36 + low, ex + 2, 37 + low), fill=GLOW[3] + (255,))
    arm(shoulder_f, front, 31)
    if frame == "throw":
        boulder(img, 92, 15, 13, 12, 41, 3)
    return img


def tiles():
    rnd = random.Random(3)
    basalt = Image.new("RGB", (32, 32))
    for y in range(32):
        for x in range(32):
            column = x // 8
            edge = x % 8 == 0 or (y + column * 9) % 16 == 0
            c = ROCK[0] if edge else ROCK[2 if x % 8 > 1 else 3]
            basalt.putpixel((x, y), tuple(max(0, min(255, v + rnd.randint(-5, 5))) for v in c))
    magma = Image.new("RGB", (32, 32))
    spots = [(rnd.uniform(0, 32), rnd.uniform(4, 32)) for _ in range(7)]
    for y in range(32):
        for x in range(32):
            ds = sorted(min(abs(x - a), 32 - abs(x - a)) ** 2 + (y - b) ** 2 for a, b in spots)
            edge = math.sqrt(ds[1]) - math.sqrt(ds[0])
            c = GLOW[3] if y < 2 else GLOW[2] if edge < 1.5 or y < 4 else GLOW[1] if edge < 4 else GLOW[0] if edge < 7 else ROCK[1]
            magma.putpixel((x, y), c)
    os.makedirs(ART + "tiles", exist_ok=True)
    basalt.save(ART + "tiles/lairBasalt.png")
    magma.save(ART + "tiles/magma.png")


FRAMES = ["idle", "walkA", "walkB", "raise", "slam", "throw", "erupt", "cracked"]
if __name__ == "__main__":
    sheet = Image.new("RGBA", (len(FRAMES) * (CELL + GAP) - GAP, CELL))
    for i, name in enumerate(FRAMES):
        sheet.paste(golem(name), (i * (CELL + GAP), 0))
    sheet.save(ART + "creatures/magmaGolem.png")
    tiles()
