"""Draws the Ice Phoenix's sheet and its fortress's tiles(placeholder art, edit the pngs by hand after):
creatures/icePhoenix.png, tiles/lairIce.png, lairIceLamp.png, lairCrystal.png and birdNest.png, icons/egg.png in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, os, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
CELL, GAP = 128, 2          # 64 at the 16 pixel layout, a pixel between cells
ICE = [(24, 44, 92), (44, 88, 156), (84, 148, 212), (142, 204, 240), (206, 238, 252), (246, 254, 255)]
GOLD = [(150, 96, 40), (236, 190, 96)]
OUTLINE = (14, 22, 52)


def turn(x, y, angle):
    c, s = math.cos(angle), math.sin(angle)
    return x * c - y * s, x * s + y * c


def feather(d, base, angle, length, width, tone):
    """A long pointed feather from base, its quill lit"""
    pts = [(0, -width * .35), (length * .55, -width * .5), (length, 0), (length * .6, width * .5), (0, width * .35)]
    d.polygon([(base[0] + turn(x, y, angle)[0], base[1] + turn(x, y, angle)[1]) for x, y in pts], fill=ICE[tone] + (255,))
    tip = turn(length * .9, 0, angle)
    d.line((base[0], base[1], base[0] + tip[0], base[1] + tip[1]), fill=ICE[min(5, tone + 1)] + (255,))


def wing(d, root, spread, length, dark):
    """A fan of feathers from root around the angle spread, long ones at the front edge"""
    n = 8
    for i in range(n):
        t = i / (n - 1)
        angle = spread + (t - .1) * 1.25
        base = (root[0] + math.cos(spread) * length * .32 * (1 - t), root[1] + math.sin(spread) * length * .32 * (1 - t))
        feather(d, base, angle, length * (1 - .5 * t), 11, (1 if dark else 2) + (i % 2))
    for i in range(5):                      # Short ones over their roots
        t = i / 4
        feather(d, root, spread + t * 1.1, length * (.48 - .14 * t), 9, 2 if dark else 4)


def outline(img):
    px, src = img.load(), img.copy().load()
    for y in range(CELL):
        for x in range(CELL):
            if src[x, y][3] == 0 and any(0 <= x + i < CELL and 0 <= y + j < CELL and src[x + i, y + j][3] > 0
                                         for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                px[x, y] = OUTLINE + (255,)
    return img


def bird(frame):
    img = Image.new("RGBA", (CELL, CELL))
    d = ImageDraw.Draw(img)
    dive = frame == "dive"
    lift = {"flyA": 4, "flyC": -4}.get(frame, 0)
    cx, cy = 66, 70 + lift
    tilt = .55 if dive else -.5 if frame == "cast" else -.12

    def at(x, y):
        a, b = turn(x, y, tilt)
        return cx + a, cy + b

    far, near = {"flyA": (-2.0, -2.3), "flyB": (-2.75, -3.0), "flyC": (2.35, 2.2), "dive": (-2.85, -3.0),
                 "cast": (-1.2, -2.2)}[frame]
    if frame == "flyC":             # Swept down, the fan runs the other way
        for root, spread, dark in ((at(6, -4), far, True),):
            wing(d, root, spread - 1.1, 48, dark)
    else:
        wing(d, at(8, -6), far, 50, True)
    for i in range(5):              # The tail streams out behind
        feather(d, at(-14, 2), math.pi + tilt + (i - 2) * .16, 46 - abs(i - 2) * 7, 8, 2 + (i % 2) + (i == 2))
    for i in (-1, 1):               # An eye on two of them
        x, y = at(-46, 2 + i * 7)
        d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=GOLD[1] + (255,))
    # The body, the neck and the head in balls, lit from the top
    balls = [(-10, 1, 9), (-2, 0, 12), (7, -2, 12), (15, -8, 9), (20, -15, 7), (25, -21, 7.5)]
    for shade, inset, dy in ((2, 0, 0), (3, 2, -1.5), (4, 5, -3)):
        for x, y, r in balls:
            a, b = at(x, y)
            r -= inset
            if r > 0:
                d.ellipse((a - r, b + dy - r, a + r, b + dy + r), fill=ICE[shade] + (255,))
    d.polygon([at(31, -24), at(43, -19), at(31, -17)], fill=GOLD[1] + (255,))
    d.polygon([at(31, -19), at(41, -18.5), at(31, -16)], fill=GOLD[0] + (255,))
    for i in range(4):              # Its crest, spikes of ice
        feather(d, at(23 - i * 2, -26 + i), tilt - 1.75 - i * .32, 18 - i * 2, 5, 4 + (i == 0))
    x, y = at(27, -22)
    d.rectangle((x - 1, y - 1, x + 1, y + 1), fill=OUTLINE + (255,))
    d.point((x, y - 1), fill=ICE[5] + (255,))
    if not dive:
        for i in (-4, 3):           # Claws
            a, b = at(i, 11)
            d.line((a, b, a - 2, b + 8), fill=GOLD[0] + (255,), width=2)
            d.line((a - 2, b + 8, a + 3, b + 9), fill=GOLD[1] + (255,))
    if frame == "flyC":
        wing(d, at(2, -4), near - .95, 54, False)
    else:
        wing(d, at(2, -6), near, 56, False)
    return outline(img)


def egg(cracked, size=CELL):
    """The egg, cracks glowing once it is about to hatch"""
    img = Image.new("RGBA", (CELL, CELL))
    px = img.load()
    rnd = random.Random(4)
    for y in range(CELL):
        for x in range(CELL):
            dx, dy = (x - 64) / 25, (y - 88) / 34
            r = math.hypot(dx * (1 + .22 * -dy), dy)
            if r <= 1:
                light = .62 - .45 * (dx + .3) - .4 * dy + .1 * math.sin((x + y * 2) * .35) + rnd.uniform(-.03, .03)
                px[x, y] = ICE[max(1, min(5, int(light * 5)))] + (255,)
    d = ImageDraw.Draw(img)
    for i in range(6):              # Ice grown up around its foot
        x = 38 + i * 10
        h = (16, 26, 12, 14, 24, 14)[i]
        d.polygon(((x - 6, 122), (x + (i - 2.5) * 2, 122 - h), (x + 6, 122)), fill=ICE[2 + i % 3] + (255,))
    if cracked:
        for pts in (((52, 66), (60, 76), (54, 86), (64, 96), (60, 108)), ((60, 76), (72, 74), (80, 84)), ((64, 96), (76, 100))):
            d.line(pts, fill=ICE[0] + (255,), width=4)
            d.line(pts, fill=ICE[5] + (255,), width=2)
    return outline(img)


def tiles():
    rnd = random.Random(6)
    ice = Image.new("RGB", (32, 32))
    base = [(38, 62, 104), (58, 92, 142), (78, 118, 168), (118, 164, 206)]
    for y in range(32):
        for x in range(32):
            row = y // 16
            bx, by = (x + row * 8) % 16, y % 16
            c = base[0] if by == 15 or bx == 15 else base[3] if by == 0 or bx == 0 else base[2] if (bx + by) % 11 < 2 else base[1]
            ice.putpixel((x, y), tuple(v + rnd.randint(-4, 4) for v in c))
    lamp = ice.copy()
    for y in range(32):
        for x in range(32):
            r = abs(x - 15.5) + abs(y - 15.5)
            if r < 12:
                lamp.putpixel((x, y), base[0] if r > 10 else ICE[3] if r > 7 else ICE[4] if r > 4 else ICE[5])
    crystal = Image.new("RGBA", (32, 32))
    for cx, cy, w, h in ((10, 19, 4, 8), (22, 18, 4, 9), (16, 15, 6, 13)):      # Three points, the big one in front
        for y in range(32):
            for x in range(32):
                r = abs(x - cx) / w + abs(y - cy) / h
                if r <= 1:
                    crystal.putpixel((x, y), (OUTLINE if r > .82 else ICE[5] if x < cx and r < .5 else ICE[4] if x < cx else ICE[3]) + (255,))
    sheet = Image.open(ART + "blocks.png").convert("RGBA")
    order = 24                      # pineLeaves in TILE_ORDER(assets/assetLoader), 34 art pixels a cell
    nest = sheet.crop((order * 34, 0, order * 34 + 32, 32))
    d = ImageDraw.Draw(nest)
    for x, tone in ((15, 5),):
        d.ellipse((x - 4, 9, x + 5, 21), fill=(60, 60, 80, 255))
        d.ellipse((x - 3, 10, x + 4, 20), fill=((232, 222, 200) if tone == 4 else (250, 244, 228)) + (255,))
    for y in range(17, 28):
        half = 14 - max(0, y - 20) * 1.1
        for x in range(32):
            if abs(x - 15.5) <= half:
                edge = abs(x - 15.5) > half - 1 or y == 27
                nest.putpixel((x, y), ((58, 38, 24) if edge else rnd.choice([(150, 108, 62), (120, 82, 46), (92, 62, 36)])) + (255,))
    icon = Image.new("RGBA", (32, 32))
    for y in range(32):             # Grey, the item tints it
        for x in range(32):
            dx, dy = (x - 15.5) / 9.5, (y - 17) / 13
            r = math.hypot(dx * (1 - .22 * dy), dy)
            if r <= 1:
                light = .75 - .3 * dx - .3 * dy
                v = 60 if r > .88 else 255 if light > .95 else 225 if light > .6 else 180
                icon.putpixel((x, y), (v, v, v, 255))
    for folder in ("tiles", "icons"):
        os.makedirs(ART + folder, exist_ok=True)
    ice.save(ART + "tiles/lairIce.png")
    lamp.save(ART + "tiles/lairIceLamp.png")
    crystal.save(ART + "tiles/lairCrystal.png")
    nest.save(ART + "tiles/birdNest.png")
    icon.save(ART + "icons/egg.png")


FRAMES = ["flyA", "flyB", "flyC", "dive", "cast", "egg", "eggCracked"]
if __name__ == "__main__":
    sheet = Image.new("RGBA", (len(FRAMES) * (CELL + GAP) - GAP, CELL))
    for i, name in enumerate(FRAMES):
        sheet.paste(egg(name == "eggCracked") if name.startswith("egg") else bird(name), (i * (CELL + GAP), 0))
    sheet.save(ART + "creatures/icePhoenix.png")
    tiles()
