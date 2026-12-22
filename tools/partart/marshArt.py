"""Draws the marsh(placeholder art, edit the pngs by hand after): tiles mud, mossyMud, bog, deepBog, willowLog, willowLeaves,
willowVines and reeds, icons/firefly.png and backgrounds/marsh in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, os, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
MUD = [(44, 34, 30), (58, 45, 37), (72, 56, 44), (88, 70, 54)]
MOSS = [(52, 66, 32), (74, 92, 42), (100, 120, 54), (130, 148, 70)]
BOG = [(48, 60, 30), (66, 82, 36), (88, 106, 44), (118, 138, 58), (164, 180, 88)]
WILLOW = [(36, 58, 42), (52, 82, 52), (74, 108, 62), (104, 140, 76)]
BARK = [(46, 38, 34), (66, 54, 46), (88, 74, 60), (110, 94, 74)]


def noise(seed, wrap=32):
    """Smooth repeating noise 0-1 over a tile, from a few waves"""
    r = random.Random(seed)
    waves = [(r.randint(-3, 3), r.randint(-3, 3) or 1, r.random() * 6.28) for _ in range(7)]
    return lambda x, y: .5 + sum(math.sin((x * a + y * b) * 2 * math.pi / wrap + p) for a, b, p in waves) / 9


def tile(name, paint):
    img = Image.new("RGBA", (32, 32))
    for y in range(32):
        for x in range(32):
            c = paint(x, y)
            if c:
                img.putpixel((x, y), tuple(c) + ((255,) if len(c) == 3 else ()))
    return img


def pick(colors, v):
    return colors[max(0, min(len(colors) - 1, int(v * len(colors))))]


def mud(seed):
    n, r = noise(seed), random.Random(seed)
    img = tile("mud", lambda x, y: pick(MUD[:3], n(x, y) + r.uniform(-.12, .12)))
    for _ in range(7):                      # Pebbles and wet glints
        x, y = r.randint(1, 28), r.randint(1, 29)
        img.putpixel((x, y), MUD[3] + (255,)); img.putpixel((x + 1, y), MUD[3] + (255,)); img.putpixel((x + 1, y + 1), MUD[0] + (255,))
    return img


def tiles():
    os.makedirs(ART + "tiles", exist_ok=True)
    mud(3).save(ART + "tiles/mud.png")
    top, r = mud(3), random.Random(8)
    for x in range(32):                     # Moss hanging over the edge in uneven tufts
        deep = 6 + int(2.5 * math.sin(x * math.pi / 8) + r.choice([0, 0, 1, 3]))
        for y in range(deep):
            shade = 3 if y < 2 else 2 if y < deep - 3 else 1 if y < deep - 1 else 0
            top.putpixel((x, y), MOSS[max(0, shade - (r.random() < .25))] + (255,))
    top.save(ART + "tiles/mossyMud.png")

    n, r = noise(11), random.Random(12)
    deep = tile("deepBog", lambda x, y: pick(BOG[:3], n(x, y * 1) * .8 + r.uniform(-.06, .06)))
    deep.save(ART + "tiles/deepBog.png")
    bog = deep.copy()
    for x in range(32):                     # The surface sits a bit lower than the ground, scum floating on it
        line = 4 + round(.9 * math.sin(x * math.pi / 8))
        for y in range(line):
            bog.putpixel((x, y), (0, 0, 0, 0))
        for y, c in ((line, 4), (line + 1, 3), (line + 2, 3), (line + 3, 2)):
            bog.putpixel((x, y), BOG[c] + (255,))
    for x, y, w in ((4, 11, 6), (17, 9, 8), (24, 15, 5), (9, 19, 7)):
        for i in range(w):
            bog.putpixel(((x + i) % 32, y), BOG[3] + (255,))
    bog.save(ART + "tiles/bog.png")

    r = random.Random(20)
    streak = [r.random() for _ in range(32)]

    def bark(x, y):
        if x < 9 or x > 22:
            return None
        if x in (9, 22):
            return BARK[0]
        light = 1 - abs(x - 13) / 11
        return pick(BARK, light * .75 + streak[(x * 3 + (y + int(2 * math.sin(y * math.pi / 8))) // 8) % 32] * .3)
    tile("log", bark).save(ART + "tiles/willowLog.png")

    n, r = noise(31), random.Random(32)

    def leaves(x, y):
        v = n(x, y) + r.uniform(-.2, .2) + .12 * math.sin(x * math.pi / 2)
        return None if v < .12 else pick(WILLOW, v)
    tile("leaves", leaves).save(ART + "tiles/willowLeaves.png")

    vines, r = Image.new("RGBA", (32, 32)), random.Random(41)
    for i, x0 in enumerate((2, 7, 12, 17, 22, 27)):      # Strands that carry on into the tile under them
        for y in range(32):
            x = x0 + round(1.4 * math.sin(y * math.pi / 16 + i * 1.9))
            shade = 1 + (i + y // 8) % 2
            vines.putpixel((x, y), WILLOW[shade] + (255,))
            if y % 4 < 2:
                side = -1 if (y // 4 + i) % 2 else 1
                vines.putpixel((x + side, y), WILLOW[shade + 1] + (255,))
                if y % 4 == 1 and 0 <= x + side * 2 < 32:
                    vines.putpixel((x + side * 2, y), WILLOW[shade] + (255,))
    vines.save(ART + "tiles/willowVines.png")

    reeds = Image.new("RGBA", (32, 32))
    d = ImageDraw.Draw(reeds)
    stems = [(4, 13, -1), (8, 4, -2), (13, 9, 1), (17, 1, 1), (22, 7, 2), (27, 12, 2), (11, 17, -3), (20, 16, 3)]
    for i, (x, top_, lean) in enumerate(stems):
        d.line((x, 31, x + lean, top_), fill=MOSS[1 + i % 3] + (255,))
        d.line((x + 1, 31, x + 1 + lean, top_ + 6), fill=MOSS[i % 2] + (255,))
        if i in (1, 3, 4):                  # Cattails
            cx = x + lean
            d.rectangle((cx - 1, top_ + 1, cx + 1, top_ + 8), fill=(104, 66, 38, 255))
            d.line((cx - 1, top_ + 1, cx - 1, top_ + 7), fill=(146, 98, 56, 255))
    reeds.save(ART + "tiles/reeds.png")

    fly = Image.new("RGBA", (32, 32))
    d = ImageDraw.Draw(fly)
    d.ellipse((5, 12, 24, 30), fill=(200, 235, 80, 60)); d.ellipse((8, 15, 21, 28), fill=(215, 245, 100, 110))
    d.ellipse((9, 15, 19, 26), fill=(150, 170, 40, 255)); d.ellipse((10, 16, 18, 25), fill=(226, 250, 110, 255))
    d.rectangle((12, 18, 14, 20), fill=(255, 255, 220, 255))
    d.ellipse((14, 8, 23, 17), fill=(34, 28, 34, 255)); d.ellipse((15, 9, 21, 14), fill=(78, 58, 60, 255))
    d.ellipse((20, 6, 26, 12), fill=(34, 28, 34, 255)); d.point((24, 8), fill=(240, 220, 160, 255))
    d.line((25, 6, 28, 3), fill=(34, 28, 34, 255)); d.line((23, 5, 24, 2), fill=(34, 28, 34, 255))
    d.polygon([(16, 10), (4, 3), (3, 9), (12, 14)], fill=(196, 220, 230, 170), outline=(120, 146, 160, 255))
    os.makedirs(ART + "icons", exist_ok=True)
    fly.save(ART + "icons/firefly.png")


def hills(w, h, base, amp, seed):
    r = random.Random(seed)
    waves = [(r.randint(1, 9), r.random() * 6.28, r.random()) for _ in range(6)]
    total = sum(a for _, _, a in waves)
    return [round(base - amp * (.5 + .5 * sum(a * math.sin(x * 2 * math.pi * f / w + p) for f, p, a in waves) / total)) for x in range(w)]


def layer(name, h, base, amp, seed, fill, rim, tree, spacing, size):
    """Half size and doubled, so its pixels are as big as the other backgrounds'. Wraps sideways"""
    w = 1024
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)
    line, r = hills(w, h, base, amp, seed), random.Random(seed + 1)

    def column(x, y1, y2, c):
        for y in range(max(0, int(y1)), min(h, int(y2))):
            img.putpixel((int(x) % w, y), c)
    x = 0
    while x < w - spacing // 2:
        if tree:                            # A leaning trunk under a wide crown with hanging strands
            s = size * r.uniform(.7, 1.15)
            foot, lean = line[x] + 3, r.uniform(-.25, .25)
            for i in range(int(s)):
                for t in range(-1 if s > 14 else 0, 2):
                    column(x + lean * i + t, foot - i, foot - i + 1, fill)
            cx, cy, half = x + lean * s, foot - s, s * .62
            for dx in range(-int(half), int(half) + 1):
                k = math.sqrt(max(0, 1 - (dx / half) ** 2))
                bottom = cy + s * .08 + (s * r.uniform(.1, .5) if dx % 2 == 0 else 0) * (.4 + abs(dx) / half)
                column(cx + dx, cy - s * .32 * k, bottom, fill)
                column(cx + dx, cy - s * .32 * k, cy - s * .32 * k + 1, rim)
        else:                               # Clumps of reeds
            for i in range(r.randint(4, 9)):
                sx, tall = x + r.randint(-6, 6), size * r.uniform(.5, 1)
                column(sx, line[sx % w] - tall, line[sx % w] + 2, fill)
                if r.random() < .45:
                    column(sx, line[sx % w] - tall, line[sx % w] - tall + 4, rim)
                    column(sx + 1, line[sx % w] - tall, line[sx % w] - tall + 4, fill)
        x += r.randint(spacing // 2, spacing * 3 // 2)
    for x in range(w):
        column(x, line[x], h, fill)
        column(x, line[x], line[x] + 1, rim)
    img.resize((w * 2, h * 2), Image.NEAREST).save(ART + "backgrounds/marsh/" + name + ".png")


def background():
    os.makedirs(ART + "backgrounds/marsh", exist_ok=True)
    sky, top, low = Image.new("RGB", (1, 64)), (112, 142, 150), (206, 208, 170)
    for y in range(64):
        t = y / 63
        sky.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, low)))
    sky.save(ART + "backgrounds/marsh/sky.png")
    layer("far", 72, 66, 14, 5, (146, 168, 150, 255), (166, 184, 160, 255), True, 46, 22)
    layer("middle", 62, 57, 8, 6, (96, 124, 100, 255), (122, 148, 112, 255), True, 78, 32)
    layer("near", 42, 38, 6, 7, (58, 82, 60, 255), (88, 108, 66, 255), False, 26, 16)


tiles()
background()
