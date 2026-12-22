"""Draws the Marsh Toad's sheet, the blocks of its hollow and the Bug Trap(placeholder art, edit the pngs by hand after):
creatures/marshToad.png, tiles/lairMud, lairMudRoots, lairLilyPad and lairGlowcap, icons/bugTrap.png in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, random
from PIL import Image

ART = "assets/art32/"
CELL, GAP = 128, 2          # 64 at the 16 pixel layout, a pixel between cells
SKIN = [(34, 52, 26), (56, 84, 36), (86, 120, 48), (122, 156, 64), (164, 192, 92)]
BELLY = [(104, 98, 58), (150, 142, 84), (192, 184, 116), (222, 216, 152), (240, 236, 184)]
WART = [(70, 40, 58), (112, 62, 84), (158, 96, 112)]
VENOM = [(96, 150, 30), (168, 220, 60), (226, 255, 140)]
OUTLINE = (18, 24, 16)
MUD = [(62, 52, 40), (90, 76, 56), (120, 103, 74), (148, 130, 94)]


def blob(img, cx, cy, rx, ry, pal, tilt=0, seed=0, flat=None):
    """A round lump lit from the top left with an outline, flat cuts it off below a row"""
    rnd = random.Random(seed)
    c, s = math.cos(tilt), math.sin(tilt)
    px = img.load()
    def inside(x, y):
        u, v = (x - cx) * c + (y - cy) * s, -(x - cx) * s + (y - cy) * c
        return (u / rx) ** 2 + (v / ry) ** 2 <= 1 and (flat is None or y <= flat)
    r = int(max(rx, ry)) + 2
    for y in range(int(cy) - r, int(cy) + r + 1):
        for x in range(int(cx) - r, int(cx) + r + 1):
            if not (0 <= x < img.width and 0 <= y < img.height and inside(x, y)):
                continue
            if not (inside(x - 1, y) and inside(x + 1, y) and inside(x, y - 1) and inside(x, y + 1)):
                px[x, y] = OUTLINE + (255,)
                continue
            u, v = (x - cx) / rx, (y - cy) / ry
            shade = .55 - .28 * u - .5 * v + (.07 if (x + y) % 2 else 0) + rnd.uniform(-.03, .03)
            px[x, y] = pal[max(0, min(4, int(shade * 5)))] + (255,)


def dot(img, x, y, r, color):
    for j in range(-r, r + 1):
        for i in range(-r, r + 1):
            if i * i + j * j <= r * r + .5 and 0 <= x + i < img.width and 0 <= y + j < img.height:
                img.putpixel((int(x + i), int(y + j)), color + (255,))


def limb(img, points, r, pal):
    n = 14
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        for i in range(n + 1):
            blob(img, x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, r + 1, r + 1, [OUTLINE] * 5)
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        for i in range(n + 1):
            x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
            dot(img, round(x), round(y), int(r - 1), pal[2])
            dot(img, round(x - r * .3), round(y - r * .35), max(1, int(r * .4)), pal[3])


def foot(img, x, y, pal=SKIN):
    for toe in (0, 6, 12):
        blob(img, x + toe, y, 5, 3.4, pal)


def toad(frame):
    img = Image.new("RGBA", (CELL, CELL))
    low = {"crouch": 9, "stuck": 6}.get(frame, 0)
    puff = {"puff": 7, "crouch": 2}.get(frame, 0)
    air = frame == "leap"
    lift = -16 if air else 0
    tilt = -.42 if air else -.16 if frame in ("idle", "puff", "mouth") else -.04
    cx, cy = 58, 88 + low + lift

    # Far legs, darker
    dark = [OUTLINE, SKIN[0], SKIN[0], SKIN[1], SKIN[2]]
    if air:
        limb(img, [(40, 92), (24, 106), (14, 116)], 6, dark)
        limb(img, [(84, 84), (104, 92), (112, 100)], 4, dark)
    else:
        limb(img, [(88, 98 + low), (94, 112), (92, 122)], 5, dark)
        foot(img, 90, 124, dark)
    # Body, its belly and throat
    blob(img, cx, cy, 40, 29 - low * .5, SKIN, tilt, 1, 125)
    blob(img, cx + 18, cy + 12 - low * .4, 26 + puff * .5, 15 + puff * .4, BELLY, tilt - .1, 2, 125)
    hx, hy = cx + 28, cy - 14 + low * .4 - (6 if air else 0)
    if puff:
        blob(img, hx + 7, hy + 16, 14 + puff, 9 + puff, BELLY, 0, 3, 125)
    # Head
    open_ = frame in ("mouth", "stuck")
    if open_:
        blob(img, hx + 4, hy + 11, 20, 8, BELLY, .18, 4)
        blob(img, hx + 7, hy + 6, 17, 7, [(66, 16, 30), (66, 16, 30), (96, 24, 42), (120, 36, 54), (150, 56, 70)], .1)
        blob(img, hx + 1, hy - 4, 23, 11, SKIN, -.18, 5)
    else:
        blob(img, hx, hy, 24, 15, SKIN, tilt * .5, 5)
        for i in range(34):         # The mouth, a long low smile
            t = i / 33
            x, y = hx - 9 + 31 * t, hy + 5 + math.sin(t * math.pi) * 3 - t * 2
            img.putpixel((int(x), int(y)), OUTLINE + (255,))
            img.putpixel((int(x), int(y) + 1), BELLY[1] + (255,))
    # Eye on its bump
    ex, ey = hx + 5, hy - 14 + (2 if open_ else 0)
    blob(img, ex, ey, 9, 8, SKIN, 0, 6)
    if frame == "stuck":            # Squeezed shut
        for i in range(-4, 5):
            img.putpixel((int(ex + 1 + i), int(ey - 1 + abs(i) * .5)), OUTLINE + (255,))
            img.putpixel((int(ex + 1 + i), int(ey + abs(i) * .5)), OUTLINE + (255,))
    else:
        blob(img, ex + 2, ey, 5.4, 5, [(150, 90, 10), (200, 130, 20), (240, 176, 40), (255, 214, 80), (255, 240, 150)])
        for i in range(-3, 4):
            for j in (0, 1):
                img.putpixel((int(ex + 2 + i), int(ey + j)), OUTLINE + (255,))
        img.putpixel((int(ex), int(ey - 2)), (255, 255, 240, 255))
    # Warts along its back, some full of venom
    rnd = random.Random(9)
    for i in range(11):
        a = math.pi * (1.02 + .62 * i / 10)
        k = .62 + .26 * (i % 2)
        u, v = math.cos(a) * 40 * k, math.sin(a) * (29 - low * .5) * k
        x, y = cx + u * math.cos(tilt) - v * math.sin(tilt), cy + u * math.sin(tilt) + v * math.cos(tilt)
        r = rnd.choice((2, 3, 3))
        full = i % 3 == 1
        dot(img, x, y, r + 1, OUTLINE if not full else VENOM[0])
        dot(img, x, y, r, VENOM[1] if full else WART[1])
        dot(img, x - 1, y - 1, 1, VENOM[2] if full else WART[2])
    # Near legs
    if air:
        limb(img, [(36, 88), (24, 104), (10, 114)], 7, SKIN)
        blob(img, 36, 86, 17, 13, SKIN, .5, 7)
        foot(img, 7, 119)
        limb(img, [(78, 86), (96, 98), (104, 110)], 5, SKIN)
        foot(img, 102, 112)
    else:
        limb(img, [(22, 112), (40, 120), (46, 122)], 5, SKIN)
        blob(img, 32, 101 + low * .8, 20, 17 - low * .4, SKIN, -.5, 7, 125)
        foot(img, 40, 124)
        limb(img, [(74, 102 + low * .7), (70 - low * .5, 112), (76, 122)], 6, SKIN)
        foot(img, 76, 124)
    return img


def wrap(v):
    return min(v % 32, 32 - v % 32)


def mud(roots):
    rnd = random.Random(5)
    img = Image.new("RGBA", (32, 32))
    lumps = [(rnd.uniform(0, 32), rnd.uniform(0, 32), rnd.uniform(.8, 1.2)) for _ in range(9)]
    for y in range(32):
        for x in range(32):
            ds = sorted(math.hypot(wrap(x - a), wrap(y - b)) * k for a, b, k in lumps)
            edge = ds[1] - ds[0]
            shade = 0 if edge < 1 else 1 if edge < 3 else 2 if ds[0] > 2.4 else 3
            c = MUD[shade]
            img.putpixel((x, y), tuple(v + rnd.randint(-3, 3) for v in c) + (255,))
    if roots:
        for start, sway, r in ((5, 3, 2), (15, -4, 1), (24, 2, 2)):
            for y in range(32):
                x = start + round(math.sin(y / 32 * math.tau) * sway)
                for i in range(-r, r + 1):
                    c = (64, 44, 28) if abs(i) == r else (176, 136, 86) if i < 0 else (134, 100, 62)
                    img.putpixel(((x + i) % 32, y), c + (255,))
    return img


def lily():
    bog = Image.open(ART + "tiles/bog.png").convert("RGBA").resize((32, 32), Image.NEAREST)
    img = Image.new("RGBA", (32, 32), (46, 50, 28, 255))
    img.alpha_composite(bog)
    for y in range(0, 7):
        for x in range(32):
            wide = 15.5 - (0 if y in (1, 2, 3) else 1 if y in (0, 4) else 3)
            d = abs(x - 15.5)
            if d <= wide and not (x in (21, 22) and y < 3):
                edge = d > wide - 1 or y == 6
                c = (24, 48, 22) if edge else (120, 176, 74) if y == 0 else (82, 138, 56) if y < 3 else (52, 98, 42)
                img.putpixel((x, y), c + (255,))
    return img


def glowcap():
    img = Image.new("RGBA", (32, 32))
    for cx, cy, r, foot_y in ((11, 14, 8, 27), (22, 19, 6, 29), (15, 24, 4, 30)):
        for y in range(cy, foot_y):
            for i in (-1, 0, 1):
                img.putpixel((cx + i, y), ((196, 206, 160) if i < 1 else (140, 150, 110)) + (255,))
        for y in range(cy - r, cy + 2):
            for x in range(cx - r, cx + r + 1):
                d = math.hypot(x - cx, (y - cy) * 1.25)
                if d <= r:
                    c = (40, 92, 40) if d > r - 1 or y == cy + 1 else (226, 255, 170) if d < r * .35 else (150, 232, 96) if x < cx + 2 else (92, 180, 66)
                    img.putpixel((x, y), c + (255,))
    return img


def trap():
    """A woven cage with an arcanite rim and fireflies in it"""
    img = Image.new("RGBA", (32, 32))
    p = lambda x, y, c: img.putpixel((x, y), c + (255,)) if 0 <= x < 32 and 0 <= y < 32 else None
    for y in range(8, 27):
        half = 9 if 11 <= y <= 23 else 8
        for x in range(16 - half, 16 + half):
            edge = x in (16 - half, 15 + half)
            bar = (x - 16) % 4 == 0 or y in (13, 18, 23)
            p(x, y, (58, 40, 22) if edge else (176, 134, 76) if bar and (x + y) % 3 else (136, 98, 54) if bar else (30, 34, 26))
    for x, y in ((11, 16), (18, 20), (21, 11), (14, 21), (18, 15)):
        for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            p(x + i, y + j, (170, 200, 60))
        p(x, y, (255, 255, 190))
    for y0 in (6, 26):              # Rims
        for x in range(6, 26):
            p(x, y0, (190, 150, 255)); p(x, y0 + 1, (128, 84, 214)); p(x, y0 + 2, (60, 34, 110))
    for i in range(24):             # A handle
        a = math.pi * i / 23
        p(int(16 + math.cos(a) * 6), int(6 - math.sin(a) * 4), (92, 68, 42))
    return img


FRAMES = ["idle", "puff", "crouch", "leap", "mouth", "stuck"]
if __name__ == "__main__":
    sheet = Image.new("RGBA", (len(FRAMES) * (CELL + GAP) - GAP, CELL))
    for i, name in enumerate(FRAMES):
        sheet.paste(toad(name), (i * (CELL + GAP), 0))
    sheet.save(ART + "creatures/marshToad.png")
    mud(False).save(ART + "tiles/lairMud.png")
    mud(True).save(ART + "tiles/lairMudRoots.png")
    lily().save(ART + "tiles/lairLilyPad.png")
    glowcap().save(ART + "tiles/lairGlowcap.png")
    trap().save(ART + "icons/bugTrap.png")
