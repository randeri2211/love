"""Draws the Storm Elemental's sheet and its altar's rod(placeholder art, edit the pngs by hand after):
creatures/stormElemental.png and machines/lightningRod.png in assets/art32. Running it again
overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
CELL, GAP = 128, 2          # 64 at the 16 pixel layout, a pixel between cells
CLOUD = [(34, 36, 62), (52, 57, 92), (80, 88, 130), (122, 133, 176), (176, 188, 222)]
SPARK = [(255, 214, 80), (255, 244, 170), (255, 255, 240)]
OUTLINE = (18, 18, 36)


def cloud(img, puffs, seed):
    """Puffs(x, y, r) melted together into one cloud, lit from the top left in bands"""
    rnd = random.Random(seed)
    field = {}
    for y in range(CELL):
        for x in range(CELL):
            best = max((1 - math.hypot(x - a, y - b) / r, (a, b, r)) for a, b, r in puffs)
            if best[0] > 0:
                field[x, y] = best
    px = img.load()
    for (x, y), (depth, (a, b, r)) in field.items():
        if any((x + i, y + j) not in field for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1))):
            px[x, y] = OUTLINE + (255,)
            continue
        light = .5 - .32 * (x - a) / r - .42 * (y - b) / r + .25 * (1 - y / CELL) + rnd.uniform(-.04, .04)
        px[x, y] = CLOUD[max(0, min(4, int(light * 5)))] + (255,)


def zap(d, a, b, seed, width=1):
    rnd = random.Random(seed)
    n = 5
    pts = [(a[0] + (b[0] - a[0]) * i / n + (rnd.uniform(-5, 5) if 0 < i < n else 0),
            a[1] + (b[1] - a[1]) * i / n + (rnd.uniform(-5, 5) if 0 < i < n else 0)) for i in range(n + 1)]
    d.line(pts, fill=SPARK[0] + (255,), width=width + 2)
    d.line(pts, fill=SPARK[2] + (255,), width=width)


def storm(frame):
    img = Image.new("RGBA", (CELL, CELL))
    sway = {"hoverA": -3, "hoverB": 3}.get(frame, 0)
    if frame == "dash":                         # Stretched out behind itself
        body = [(84, 62, 22), (66, 64, 19), (48, 67, 15), (32, 70, 10), (18, 73, 6), (76, 48, 13)]
        head, hands = (94, 54), ((116, 62), (108, 78))
    else:
        low = 8 if frame == "stunned" else 0
        body = [(64, 52 + low, 25), (48, 58 + low, 16), (81, 58 + low, 16), (62 + sway, 78 + low, 16),
                (60 - sway, 95 + low, 10), (64 + sway * 2, 108 + low, 6), (56, 36 + low, 14), (72, 34 + low, 15)]
        head = (70, 48 + low)
        hands = {"cast": ((28, 26), (104, 24)), "stunned": ((34, 98), (96, 100))}.get(frame, ((30, 74 + sway), (102, 72 - sway)))
    d = ImageDraw.Draw(img)
    shoulders = ((74, 62), (80, 66)) if frame == "dash" else ((44, 58), (84, 58))
    for i, (s, h) in enumerate(zip(shoulders, hands)):
        zap(d, s, h, 3 + i + len(frame), 2)
    cloud(img, body, 5)
    hand = Image.new("RGBA", (CELL, CELL))
    cloud(hand, [(h[0], h[1], 9) for h in hands], 8)
    img.alpha_composite(hand)
    d = ImageDraw.Draw(img)
    if frame != "stunned":
        zap(d, (body[0][0] - 12, body[0][1] + 14), (body[0][0] + 12, body[0][1] + 22), 21)
    for dx in (0, 13):                          # Slanted eyes, dim when it is stunned
        x, y = head[0] + dx, head[1]
        c = CLOUD[4] if frame == "stunned" else SPARK[1]
        if frame == "stunned":
            d.line((x - 2, y - 2, x + 3, y + 3), fill=c + (255,), width=2)
            d.line((x - 2, y + 3, x + 3, y - 2), fill=c + (255,), width=2)
        else:
            d.polygon(((x - 3, y - 3 + (dx and 2)), (x + 4, y - 1 - (dx and 2)), (x + 3, y + 3), (x - 2, y + 3)), fill=c + (255,))
            d.rectangle((x, y, x + 1, y + 1), fill=SPARK[2] + (255,))
    return img


def rod():
    """The altar's rod, 1 x 3 tiles: a copper pole on a foot, a coil, three rings and a ball under its point"""
    img = Image.new("RGBA", (32, 96))
    d = ImageDraw.Draw(img)
    out, dark, mid, lit, hot = [c + (255,) for c in ((44, 20, 22), (112, 52, 34), (190, 98, 54), (240, 158, 94), (255, 216, 164))]

    def bar(x1, y1, x2, y2):        # A round piece: dark edge, lit from the left
        d.rectangle((x1, y1, x2, y2), fill=out)
        for x in range(x1 + 1, x2):
            t = (x - x1) / (x2 - x1)
            d.line((x, y1 + 1, x, y2 - 1), fill=hot if .2 < t < .32 else lit if t < .42 else mid if t < .7 else dark)

    bar(13, 18, 18, 94)             # The pole
    bar(9, 84, 22, 89)              # The foot
    bar(5, 89, 26, 95)
    for y in range(62, 82, 4):      # The coil
        bar(11, y, 20, y + 3)
    for y, r in ((50, 7), (42, 6), (34, 5)):    # Rings, smaller going up
        bar(15 - r, y, 16 + r, y + 4)
    d.polygon(((15, 0), (16, 0), (19, 14), (12, 14)), fill=out)
    d.polygon(((15, 2), (16, 2), (17, 14), (13, 14)), fill=lit)
    d.line((15, 3, 14, 14), fill=hot)
    for y in range(13, 28):         # The ball
        for x in range(8, 24):
            r = math.hypot(x - 15.5, y - 20)
            if r <= 7.3:
                shade = math.hypot(x - 13, y - 17)
                img.putpixel((x, y), out if r > 6.3 else hot if shade < 1.6 else lit if shade < 4 else mid if shade < 7 else dark)
    img.save(ART + "machines/lightningRod.png")


FRAMES = ["hoverA", "hoverB", "cast", "dash", "stunned"]
if __name__ == "__main__":
    sheet = Image.new("RGBA", (len(FRAMES) * (CELL + GAP) - GAP, CELL))
    for i, name in enumerate(FRAMES):
        sheet.paste(storm(name), (i * (CELL + GAP), 0))
    sheet.save(ART + "creatures/stormElemental.png")
    rod()
