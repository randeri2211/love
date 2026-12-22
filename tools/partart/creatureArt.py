"""Draws the sheets of the Magma Golem, the Storm Elemental, the Ice Phoenix and the beetle(edit the pngs by hand after):
creatures/magmaGolem.png, stormElemental.png, icePhoenix.png and beetle.png in assets/art32. Running it again overwrites
them, name some to draw only those: creatureArt.py golem beetle. Run it from the project folder with a Python that has
Pillow and numpy."""
import math, random, sys
import numpy as np
from PIL import Image, ImageDraw

ART = "assets/art32/creatures/"
CELL, GAP = 128, 2          # 64 at the 16 pixel layout, a pixel between cells
LIGHT = np.array([-.5, -.75])


def turn(x, y, angle):
    c, s = math.cos(angle), math.sin(angle)
    return x * c - y * s, x * s + y * c


def noise(seed, step):
    """Smooth values from -1 to 1 over a cell"""
    r = np.random.RandomState(seed)
    n = CELL // step + 2
    small = Image.fromarray((r.rand(n, n) * 255).astype("uint8"))
    big = small.resize((n * step, n * step), Image.BICUBIC).crop((0, 0, CELL, CELL))
    return np.asarray(big, float) / 127.5 - 1


def shaded(img, mask, colors, bevel, out, rough=None, amount=.25, bias=0, flat=.52):
    """Fills a mask like a solid piece lit from the top left: its edges round off over bevel pixels, in the colors dark to
    light, with an outline of its own"""
    depth, inner = np.zeros(mask.shape), mask.copy()
    edge = None
    for i in range(bevel + 1):
        p = np.pad(inner, 1)
        smaller = inner & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
        if i % 2:
            smaller &= p[:-2, :-2] & p[2:, 2:] & p[:-2, 2:] & p[2:, :-2]
        if edge is None:
            edge = inner & ~smaller
        inner = smaller
        depth += inner
    depth = np.sqrt(np.maximum(0, 1 - (1 - depth / (bevel + 1)) ** 2)) * bevel
    for i in range(2):
        p = np.pad(depth, 1, mode="edge")
        depth = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:] + depth * 2) / 6
    gy, gx = np.gradient(depth)
    light = flat + bias - (gx * -LIGHT[0] + gy * -LIGHT[1]) * -.42
    if rough is not None:
        light = light + rough * amount
    index = np.clip((light * len(colors)).astype(int), 0, len(colors) - 1)
    px = np.array(img)
    px[mask] = np.concatenate([np.array(colors)[index[mask]], np.full((mask.sum(), 1), 255)], 1)
    if out is not None:
        px[edge] = out + (255,)
    img.paste(Image.fromarray(px.astype("uint8")))


def polygon(points):
    m = Image.new("L", (CELL, CELL))
    ImageDraw.Draw(m).polygon([(round(x), round(y)) for x, y in points], fill=255)
    return np.asarray(m) > 0


def outline(img, color):
    a = np.array(img)
    solid = np.pad(a[..., 3] > 0, 1)
    near = solid[:-2, 1:-1] | solid[2:, 1:-1] | solid[1:-1, :-2] | solid[1:-1, 2:]
    a[near & (a[..., 3] == 0)] = color + (255,)
    return Image.fromarray(a)


# ---- The Magma Golem: plates of rock over a body of magma that shows between them
ROCK = [(30, 26, 38), (46, 40, 54), (66, 58, 74), (90, 80, 96), (120, 108, 122), (156, 142, 150)]
BACK = [(24, 20, 32), (34, 29, 43), (48, 42, 57), (64, 56, 71), (82, 73, 88)]
GLOW = [(120, 26, 14), (206, 62, 16), (250, 130, 30), (255, 196, 80), (255, 244, 176)]
DARK = (16, 12, 20)


def limb(img, points, widths, hot):
    """The magma inside an arm or a leg"""
    d = ImageDraw.Draw(img)
    for grow, color in ((0, GLOW[0]), (-3, GLOW[1]), (-6, GLOW[2]), (-9, GLOW[3]))[:2 + min(2, int(hot))]:
        for (a, b), w in zip(zip(points, points[1:]), widths):
            w += grow
            if w > 0:
                d.line((a, b), fill=color + (255,), width=w)
                for p in (a, b):
                    d.ellipse((p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2), fill=color + (255,))


def slab(img, a, b, wa, wb, seed, colors, trim=.14):
    """A plate of rock along a limb from a to b, wa wide at one end and wb at the other"""
    rnd = random.Random(seed)
    dx, dy = b[0] - a[0], b[1] - a[1]
    n = math.hypot(dx, dy) or 1
    ux, uy = dx / n, dy / n
    points = []
    for side in (1, -1):
        row = []
        for t in (trim, .38, .68, 1 - trim * .6):
            w = (wa + (wb - wa) * t) / 2 * rnd.uniform(.9, 1.12)
            row.append((a[0] + dx * t - uy * w * side, a[1] + dy * t + ux * w * side))
        points += row if side == 1 else row[::-1]
    shaded(img, polygon(points), colors, 5, DARK, noise(seed, 6), .16)


def rock(img, points, seed, colors=ROCK, bevel=6, bias=0):
    shaded(img, polygon(points), colors, bevel, DARK, noise(seed, 7), .17, bias)


def crack(img, points, heat):
    d = ImageDraw.Draw(img)
    d.line(points, fill=GLOW[0] + (255,), width=3)
    d.line(points, fill=GLOW[min(4, 1 + int(heat))] + (255,), width=1 if heat < 2 else 2)


def fist(img, x, y, seed, colors, hot, down):
    shape = [(-13, -8), (-6, -13), (6, -13), (13, -7), (14, 4), (10, 12), (-9, 12), (-14, 5)]
    rock(img, [(x + a, y + b) for a, b in shape], seed, colors)
    d = ImageDraw.Draw(img)
    for i in (-5, 1, 7):                    # Its fingers
        y1, y2 = (y + 3, y + 11) if down else (y - 11, y - 3)
        d.line((x + i, y1, x + i, y2), fill=(GLOW[1 + (hot > 1)] if hot > .8 else DARK) + (255,))


GOLEM = {   # back elbow, back hand, front elbow, front hand, stride, how far it crouches, heat
    "idle": ((24, 76), (30, 103), (106, 78), (102, 106), 0, 0, 1),
    "walkA": ((22, 74), (22, 100), (108, 76), (112, 102), 7, 0, 1),
    "walkB": ((28, 78), (38, 104), (102, 80), (92, 107), -7, -2, 1),
    "raise": ((22, 34), (40, 16), (106, 34), (92, 16), 0, -3, 2),
    "slam": ((24, 92), (34, 114), (110, 92), (106, 114), 0, 13, 2),
    "throw": ((22, 78), (28, 102), (111, 52), (99, 39), 4, -2, 2),
    "erupt": ((22, 62), (17, 84), (108, 62), (110, 84), 0, 3, 3),
    "cracked": ((24, 90), (28, 114), (106, 92), (102, 114), 0, 14, 3),
}


def golem(frame):
    img = Image.new("RGBA", (CELL, CELL))
    be, bh, fe, fh, stride, low, hot = GOLEM[frame]
    open_ = frame == "cracked"
    at = lambda points, dx=0, dy=0: [(x + dx, y + dy + low) for x, y in points]
    bs, fs = (39, 50 + low), (87, 52 + low)
    up = frame in ("raise", "throw")
    # The arm and the leg behind
    limb(img, [bs, be, bh], (15, 15), hot)
    slab(img, bs, be, 19, 16, 11, BACK)
    slab(img, be, bh, 17, 23, 12, BACK)
    fist(img, bh[0], bh[1], 13, BACK, hot, frame != "raise")
    hip = 90 + low
    for x, sx, colors, seed in ((50, -stride, BACK, 21), (74, stride, ROCK, 22)):
        foot = x + sx + (3 if colors is ROCK else -3)
        limb(img, [(x, hip), (foot, 118)], (17,), hot)
        if hip < 100:
            slab(img, (x, hip - 3), (foot, 114), 24, 22, seed, colors)
        rock(img, [(foot - 13, 127), (foot - 12, 117), (foot - 6, 112), (foot + 8, 112), (foot + 15, 119), (foot + 17, 127)], seed + 2, colors, 5)
    # Spikes on its back, a vent between them
    for x, y, h, lean, seed in ((36, 40, 22, -9, 31), (49, 34, 27, -5, 32), (62, 34, 19, 0, 33)):
        rock(img, at([(x - 8, y + 10), (x + lean, y - h), (x + 9, y + 8)]), seed, BACK, 5, .08)
        crack(img, at([(x + lean * .6, y - h * .55), (x + lean * .2, y - h * .1), (x, y + 6)]), hot - 1)
    # The magma of its body, then the plates over it
    limb(img, at([(62, 56), (62, 88)]), (40,), hot)
    rock(img, at([(44, 84), (58, 90), (80, 84), (78, 99), (63, 105), (48, 99)]), 41)
    rock(img, at([(43, 70), (59, 74), (59, 86), (45, 81)]), 42, ROCK, 4)
    rock(img, at([(62, 75), (82, 70), (80, 81), (63, 87)]), 43, ROCK, 4)
    gap = 6 if open_ else 1 if hot < 2 else 2
    rock(img, at([(32, 44), (46, 36), (61 - gap, 40), (60 - gap, 70), (44, 67), (35, 58)]), 44)
    rock(img, at([(64 + gap, 40), (82, 37), (94, 46), (90, 60), (82, 67), (63 + gap, 71)]), 45)
    crack(img, at([(41, 45), (48, 52), (46, 60)]), hot)
    crack(img, at([(88, 48), (78, 54), (80, 63)]), hot)
    if open_:                               # Its heart shows
        d = ImageDraw.Draw(img)
        x, y = 62, 56 + low
        for r, c in ((13, DARK), (12, GLOW[1]), (10, GLOW[2]), (7, GLOW[3]), (4, GLOW[4])):
            d.ellipse((x - r, y - r, x + r, y + r), fill=c + (255,))
    # The head, low between its shoulders
    hx, hy = (2, -4) if open_ else (-3, -7) if up else (1, -5)
    head = lambda points: at(points, hx, hy)
    rock(img, head([(64, 44), (86, 43), (87, 49), (80, 54), (68, 53)]), 51, BACK, 4)
    d = ImageDraw.Draw(img)
    d.line(head([(69, 44), (85, 43)]), fill=GLOW[2 + (hot > 1)] + (255,), width=3 if hot > 1 else 2)
    rock(img, head([(61, 37), (64, 24), (74, 19), (84, 23), (90, 33), (89, 40), (82, 42), (64, 43)]), 52, ROCK, 6, .06)
    rock(img, head([(66, 32), (77, 28), (92, 31), (90, 35), (67, 36)]), 53, ROCK, 3, .12)     # Its brow
    d = ImageDraw.Draw(img)
    for ex in (73, 83):
        d.polygon(head([(ex, 36), (ex + 5, 35), (ex + 5, 38), (ex + 1, 39)]), fill=GLOW[1 if open_ else 3] + (255,))
        if not open_:
            d.point(head([(ex + 3, 36)]), fill=GLOW[4] + (255,))
    # The arm in front, under a great shoulder
    limb(img, [fs, fe, fh], (17, 17), hot)
    slab(img, fs, fe, 22, 18, 61, ROCK)
    slab(img, fe, fh, 19, 26, 62, ROCK)
    crack(img, [((fe[0] * .7 + fh[0] * .3) - 3, fe[1] * .7 + fh[1] * .3), ((fe[0] + fh[0]) / 2 + 2, (fe[1] + fh[1]) / 2), ((fe[0] * .3 + fh[0] * .7) - 2, fe[1] * .3 + fh[1] * .7)], hot)
    if frame == "throw":                    # What it is about to throw, over its palm
        x, y = fh[0], 17
        limb(img, [(x - 3, y), (x + 3, y)], (21,), 3)
        rock(img, [(x - 15, y + 4), (x - 11, y - 9), (x - 2, y - 12), (x - 5, y - 1), (x - 3, y + 8)], 71, ROCK, 4)
        rock(img, [(x + 1, y - 12), (x + 11, y - 8), (x + 15, y + 3), (x + 7, y + 2), (x + 2, y - 4)], 72, ROCK, 4)
        rock(img, [(x, y + 1), (x + 6, y + 5), (x + 13, y + 6), (x + 5, y + 12), (x - 1, y + 11)], 73, ROCK, 3)
    fist(img, fh[0], fh[1], 63, ROCK, hot, not up)
    sx, sy = fs[0], fs[1]
    if up:
        sy -= 4
    rock(img, [(sx - 12, sy + 8), (sx - 13, sy - 3), (sx - 5, sy - 11), (sx + 5, sy - 11), (sx + 15, sy - 19), (sx + 15, sy - 7), (sx + 20, sy), (sx + 17, sy + 11), (sx + 4, sy + 15)], 64, ROCK, 7, .05)
    crack(img, [(sx - 6, sy - 5), (sx + 2, sy - 1), (sx + 1, sy + 5), (sx + 9, sy + 9)], hot)
    return img


def sheet(name, frames, draw):
    img = Image.new("RGBA", (len(frames) * (CELL + GAP) - GAP, CELL))
    for i, frame in enumerate(frames):
        img.paste(draw(frame), (i * (CELL + GAP), 0))
    img.save(ART + name + ".png")


DRAW = {"golem": lambda: sheet("magmaGolem", list(GOLEM), golem)}


# ---- The Storm Elemental: a hooded giant of thundercloud on a whirlwind, lightning inside it
CLOUD = [(22, 24, 48), (36, 40, 74), (56, 63, 106), (84, 94, 144), (124, 137, 186), (178, 192, 228), (226, 234, 250)]
SPARK = [(214, 140, 40), (255, 214, 80), (255, 246, 178), (255, 255, 245)]
NIGHT = (12, 12, 28)


def puffs(img, balls, seed, bias=0, bolts=()):
    """Balls(x, y, r) of cloud melted together, lit from the top left. bolts are lines of lightning inside that light up the
    cloud around them"""
    yy, xx = np.mgrid[0:CELL, 0:CELL].astype(float)
    wob = noise(seed, 8) * 2 + noise(seed + 1, 4) * 1.2
    mask, total, light = np.zeros((CELL, CELL), bool), np.zeros((CELL, CELL)), np.zeros((CELL, CELL))
    for x, y, r in balls:
        d = np.hypot(xx - x, yy - y) + wob
        mask |= d < r
        h = np.exp(np.clip(1 - d / r, -2, 1) * 7)       # The nearest ball counts most, soft between them
        light += h * (.55 - .30 * (xx - x) / r - .40 * (yy - y) / r)
        total += h
    light = light / total + bias + noise(seed + 2, 5) * .09 + noise(seed + 3, 3) * .04
    index = np.clip((light * 7).astype(int), 0, 6)
    colors = np.array(CLOUD)[index].astype(float)
    for (x1, y1), (x2, y2) in bolts:
        t = np.clip(((xx - x1) * (x2 - x1) + (yy - y1) * (y2 - y1)) / max(1, (x2 - x1) ** 2 + (y2 - y1) ** 2), 0, 1)
        near = np.hypot(xx - x1 - t * (x2 - x1), yy - y1 - t * (y2 - y1)) + noise(seed + 4, 6) * 2
        for reach, k, tint in ((12, .3, (120, 150, 255)), (7, .4, (190, 210, 255)), (3.5, .5, SPARK[2])):
            colors[near < reach] = colors[near < reach] * (1 - k) + np.array(tint) * k
    px = np.array(img)
    px[mask] = np.concatenate([colors[mask].astype(int), np.full((mask.sum(), 1), 255)], 1)
    p = np.pad(mask, 1)
    px[mask & ~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:])] = NIGHT + (255,)
    img.paste(Image.fromarray(px.astype("uint8")))


def bolt(img, a, b, seed, width=1, wild=5):
    rnd = random.Random(seed)
    n = max(3, int(math.hypot(b[0] - a[0], b[1] - a[1]) / 7))
    pts = [(a[0] + (b[0] - a[0]) * i / n + (rnd.uniform(-wild, wild) if 0 < i < n else 0),
            a[1] + (b[1] - a[1]) * i / n + (rnd.uniform(-wild, wild) if 0 < i < n else 0)) for i in range(n + 1)]
    d = ImageDraw.Draw(img)
    d.line(pts, fill=SPARK[1] + (255,), width=width + 2)
    d.line(pts, fill=SPARK[3] + (255,), width=width)


def whirl(img, path, seed, turn_, dim):
    """The whirlwind it stands on: rings around a path(x, y, half width), light on the front of each"""
    d = ImageDraw.Draw(img)
    for i, (x, y, w) in enumerate(path):
        h = max(3, w * .42)
        box = (x - w, y - h, x + w, y + h)
        d.ellipse(box, fill=CLOUD[1 + (i + turn_) % 2] + (255,), outline=NIGHT + (255,))
        if w > 4:
            start = (i * 47 + turn_ * 60) % 90
            d.arc((x - w + 1, y - h + 1, x + w - 1, y + h - 1), 20 + start * .4, 165, fill=CLOUD[4 - dim] + (255,), width=2)
            d.arc((x - w + 2, y - h + 1, x + w - 2, y + h - 1), 100, 150, fill=CLOUD[6 - dim * 2] + (255,), width=1)


def claw(img, x, y, angle, seed, dim):
    """A hand of cloud with fingers of lightning"""
    for k in (-.7, -.05, .6):
        tip = turn(17, 0, angle + k)
        if dim:
            ImageDraw.Draw(img).line((x, y, x + tip[0] * .8, y + tip[1] * .8), fill=CLOUD[2] + (255,), width=3)
        else:
            bolt(img, (x, y), (x + tip[0], y + tip[1]), seed + int(k * 9), 1, 2)
    puffs(img, [(x - 4, y + 2, 8), (x + 4, y + 2, 8), (x, y - 2, 9)], seed)


def storm(frame):
    img = Image.new("RGBA", (CELL, CELL))
    dim, dash = frame == "stunned", frame == "dash"
    s = {"hoverA": -1, "hoverB": 1}.get(frame, 0)
    low = 9 if dim else -3 if frame == "cast" else 0
    inside = () if dim else (((52, 60), (86, 78)),) if dash else (
        ((46, 62 + low), (66, 74 + low)), ((66, 74 + low), (84, 60 + low)), ((66, 74 + low), (63, 88 + low)))
    if dash:
        whirl(img, [(9 + i * 8, 78 - i * 1.2 + (i % 2) * 2, 4 + i * 2.1) for i in range(7)], 1, 0, 0)
        puffs(img, [(30, 62, 10), (42, 70, 13), (46, 56, 13), (58, 72, 15)], 3, -.12)
        claw(img, 98, 88, .5, 31, False)
        puffs(img, [(82, 82, 9), (72, 76, 12)], 5, -.1)
        puffs(img, [(60, 62, 20), (74, 74, 17), (70, 52, 18), (86, 64, 15)], 7, 0, inside)
        hx, hy = 92, 48
    else:
        whirl(img, [(64 + s * math.sin(i * 1.3) * 4, 123 - i * (5.4 - low * .1), 3 + i * 2.9) for i in range(8)], 1, s, dim)
        hands = {"cast": ((20, 24), (108, 22)), "stunned": ((32, 106), (98, 107))}.get(frame, ((21, 78 + s * 3), (107, 76 - s * 3)))
        angles = {"cast": (-1.9, -1.2), "stunned": (1.7, 1.4)}.get(frame, (1.9, 1.0))
        elbows = {"cast": ((24, 40), (104, 38)), "stunned": ((29, 88), (100, 88))}.get(frame, ((22, 62), (106, 60)))
        claw(img, hands[0][0], hands[0][1], angles[0], 30, dim)
        puffs(img, [(elbows[0][0], elbows[0][1], 10), ((elbows[0][0] + 36) / 2, (elbows[0][1] + 52 + low) / 2, 11)], 4, -.12)
        puffs(img, [(64, 82 + low, 14), (52, 74 + low, 13), (77, 74 + low, 13), (64, 70 + low, 18)], 6, -.1, inside)
        puffs(img, [(37, 53 + low, 15), (92, 53 + low, 15), (49, 60 + low, 17), (80, 60 + low, 17), (64, 56 + low, 17)], 7, 0, inside)
        claw(img, hands[1][0], hands[1][1], angles[1], 40, dim)
        puffs(img, [(elbows[1][0], elbows[1][1], 10), ((elbows[1][0] + 92) / 2, (elbows[1][1] + 52 + low) / 2, 12)], 5, .03)
        hx, hy = 68, 36 + low
    # The storm in its chest
    if not dim:
        if dash:
            bolt(img, (52, 60), (86, 78), 12, 2)
        else:
            bolt(img, (46, 62 + low), (66, 74 + low), 13, 1)
            bolt(img, (66, 74 + low), (84, 60 + low), 14, 1)
            bolt(img, (66, 74 + low), (63, 90 + low), 15, 1)
        for k in (-14, 0, 13):              # A crown of it
            bolt(img, (hx + k * .7, hy - 12), (hx + k * 1.35 - (12 if dash else 0), hy - 29 + abs(k) * .4), 16 + k, 1, 3)
    # Its hood, and the dark in it
    puffs(img, [(hx - 11, hy + 5, 11), (hx + 12, hy + 7, 9), (hx - 7, hy - 5, 13), (hx + 7, hy - 5, 12)], 8, .06)
    d = ImageDraw.Draw(img)
    d.ellipse((hx - 9, hy - 6, hx + 15, hy + 13), fill=NIGHT + (255,))
    d.arc((hx - 9, hy - 6, hx + 15, hy + 13), 190, 330, fill=CLOUD[1] + (255,), width=2)
    for ex, k in ((hx - 2, 1), (hx + 8, -1)):
        y = hy + 3
        if dim:
            d.line((ex - 2, y - 2, ex + 2, y + 2), fill=CLOUD[5] + (255,))
            d.line((ex - 2, y + 2, ex + 2, y - 2), fill=CLOUD[5] + (255,))
        else:
            d.polygon([(ex - 3, y - 2 - k), (ex + 3, y - 2 + k), (ex + 2, y + 2), (ex - 2, y + 2)], fill=SPARK[1] + (255,))
            d.line((ex - 1, y, ex + 1, y), fill=SPARK[3] + (255,))
    return img


STORM = ["hoverA", "hoverB", "cast", "dash", "stunned"]
DRAW["storm"] = lambda: sheet("stormElemental", STORM, storm)


# ---- The Ice Phoenix: long feathers of ice in three rows, a hooked beak and a tail of streamers
ICE = [(20, 34, 84), (34, 68, 138), (58, 112, 190), (98, 164, 226), (152, 210, 244), (208, 240, 253), (248, 255, 255)]
GOLD = [(128, 74, 30), (206, 142, 58), (250, 212, 122)]
DEEP = (10, 18, 48)


def feather(img, base, angle, length, width, tone, bend=0):
    """A feather of ice: a light half and a dark half along its quill, bent toward its end"""
    d = ImageDraw.Draw(img)
    mid, top, bottom = [], [], []
    for i in range(9):
        t = i / 8
        a = angle + bend * t * t
        x, y = turn(length * t, 0, angle + bend * t * .6)
        w = width / 2 * math.sin(math.pi * min(1, .16 + t * .84) ** 1.25) if t < 1 else 0
        nx, ny = turn(0, 1, a)
        x, y = base[0] + x, base[1] + y
        mid.append((x, y))
        top.append((x - nx * w, y - ny * w))
        bottom.append((x + nx * w, y + ny * w))
    if math.cos(angle) < 0:
        top, bottom = bottom, top
    d.polygon(top + bottom[::-1], fill=ICE[max(0, tone - 1)] + (255,), outline=DEEP + (255,))
    d.polygon([p for p in top[:-1]] + mid[::-1], fill=ICE[tone] + (255,))
    d.line(top + bottom[::-1] + top[:1], fill=DEEP + (255,))
    d.line(mid[:-1], fill=ICE[min(6, tone + 2)] + (255,))


def wing(img, root, elbow, wrist, fan, way, size, dim):
    """A wing from root over elbow to wrist: long feathers fan out from the wrist(fan is the angle of the first), shorter
    ones along the arm, small ones over all their roots. way is which way around the fan goes"""
    lerp = lambda a, b, t: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
    for i in range(6, -1, -1):              # Along the arm
        p = lerp(wrist, root, i / 7)
        feather(img, p, fan + way * (.95 + i * .13), size * (.72 - i * .045), 12, 2 + i % 2 - dim, .12 * way)
    for i in range(6, -1, -1):              # The long ones
        feather(img, wrist, fan + way * i * .165, size * (1 - i * .045), 11, 3 + i % 2 - dim, .22 * way)
    for i in range(7, -1, -1):              # The rows over them
        p = lerp(wrist, root, i / 8)
        feather(img, p, fan + way * (.35 + i * .13), size * .36, 9, 4 - dim, .1 * way)
    for i in range(6, -1, -1):
        p = lerp(wrist, elbow, i / 6) if i < 4 else lerp(elbow, root, (i - 3) / 4)
        feather(img, p, fan + way * (.45 + i * .1), size * .2, 8, 5 - dim, 0)


def bird(frame):
    img = Image.new("RGBA", (CELL, CELL))
    lift = {"flyA": 8, "flyC": -7}.get(frame, 0)
    cx, cy = {"cast": (62, 78), "dive": (66, 68)}.get(frame, (64, 70 + lift))
    tilt = {"dive": .55, "cast": -.75}.get(frame, -.18)

    def at(x, y):
        a, b = turn(x, y, tilt)
        return cx + a, cy + b
    # The tail: streamers with an eye of ice at each end
    sway = {"flyA": .1, "flyC": -.1}.get(frame, 0)
    for i, (off, length) in enumerate(((-.34, 38), (.34, 36), (-.17, 46), (.17, 44), (0, 50))):
        angle = math.pi + tilt + off + sway + (.55 if frame == "cast" else 0)
        feather(img, at(-13, 3), angle, length, 7, 2 + i % 3, -.35 + off)
        if i > 1:
            a = angle + (-.35 + off) * .55
            x, y = at(-13, 3)
            x, y = x + math.cos(a) * length * .86, y + math.sin(a) * length * .86
            d = ImageDraw.Draw(img)
            d.polygon([(x - 5, y), (x, y - 4), (x + 5, y), (x, y + 4)], fill=ICE[1] + (255,), outline=DEEP + (255,))
            d.polygon([(x - 2, y), (x, y - 2), (x + 2, y), (x, y + 2)], fill=GOLD[2] + (255,))
    poses = {   # root to elbow, elbow to wrist, first long feather, which way, size: the far wing, the near one
        "flyA": (((9, -13), (4, -17), -1.75, -1, 41), ((5, -14), (-2, -19), -2.0, -1, 45)),
        "flyB": (((-2, -13), (-12, -7), -2.75, -1, 40), ((-5, -11), (-15, -5), -2.95, -1, 43)),
        "flyC": (((6, 9), (0, 14), 1.45, 1, 40), ((3, 11), (-4, 16), 1.65, 1, 43)),
        "dive": (((-6, -13), (-15, -7), -2.75, -1, 38), ((-9, -9), (-17, -5), -2.95, -1, 41)),
        "cast": (((16, -9), (12, -16), -.75, 1, 36), ((-9, -12), (-9, -17), -2.05, -1, 48)),
    }[frame]

    def spread(root, pose, dim):
        (ex, ey), (wx, wy), fan, way, size = pose
        elbow = (root[0] + ex, root[1] + ey)
        wing(img, root, elbow, (elbow[0] + wx, elbow[1] + wy), fan, way, size, dim)
    spread(at(9, -5), poses[0], 1)
    # Legs, tucked under it
    d = ImageDraw.Draw(img)
    for i in (-5, 2):
        a, b = at(i, 9)
        x, y = turn(-7 if frame != "cast" else 1, 8, tilt)
        d.line((a, b, a + x, b + y), fill=GOLD[1] + (255,), width=2)
        for k in (-3, 0, 3):
            d.line((a + x, b + y, a + x + k - 2, b + y + 4), fill=GOLD[0] + (255,))
    # Its body and neck in one sweep, feathers down the chest
    line = [(-16, 3, 5), (-10, 2, 9), (-3, 1, 12), (5, -1, 12.5), (12, -6, 10.5), (17, -13, 8), (20, -20, 7), (24, -26, 7.5)]
    m = Image.new("L", (CELL, CELL))
    md = ImageDraw.Draw(m)
    for (x1, y1, r1), (x2, y2, r2) in zip(line, line[1:]):
        for k in range(9):
            t = k / 8
            x, y = at(x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)
            r = r1 + (r2 - r1) * t
            md.ellipse((x - r, y - r, x + r, y + r), fill=255)
    shaded(img, np.asarray(m) > 0, ICE[2:], 9, DEEP, noise(9, 5), .1, .12)
    d = ImageDraw.Draw(img)
    for x, y in ((-6, 5), (0, 8), (1, 1), (7, 4), (7, -4), (13, -1), (13, -9), (18, -8), (-10, -1), (-4, -4)):
        a, b = at(x, y)
        d.arc((a - 4, b - 4, a + 3, b + 3), 20, 150, fill=ICE[3] + (255,))
    # The head: a crest of ice, a hooked beak, a fierce eye
    for i in range(5):
        feather(img, at(23 - i * 2.2, -30 + i * 2.6), tilt - 1.95 - i * .24, 21 - i * 2.4, 6, 5 - i % 2, -.35)
    d.polygon([at(29, -30), at(37, -29), at(42, -24), at(41, -18), at(37, -22), at(29, -22)], fill=GOLD[1] + (255,), outline=DEEP + (255,))
    d.line([at(30, -28), at(36, -28), at(40, -24)], fill=GOLD[2] + (255,), width=1)
    d.line([at(30, -22), at(37, -22)], fill=GOLD[0] + (255,))
    d.polygon([at(20, -25), at(31, -26), at(26, -21)], fill=ICE[1] + (255,))
    x, y = at(26, -25)
    d.rectangle((x - 1, y - 1, x + 1, y), fill=GOLD[2] + (255,))
    d.point((x + 1, y), fill=DEEP + (255,))
    d.line([at(19, -28), at(30, -27)], fill=ICE[6] + (255,), width=1)
    if frame == "cast":                     # Its beak is open
        d.polygon([at(29, -21), at(36, -16), at(29, -18)], fill=GOLD[0] + (255,), outline=DEEP + (255,))
    spread(at(1, -5), poses[1], 0)
    return img


def egg(cracked):
    """An egg of cut ice in a ring of crystals, light between its cracks once it is about to hatch"""
    img = Image.new("RGBA", (CELL, CELL))
    for x, h, lean, seed in ((38, 34, -7, 1), (90, 36, 8, 2), (50, 26, -3, 3), (78, 24, 4, 4)):
        shaded(img, polygon([(x - 8, 122), (x + lean - 2, 122 - h), (x + lean + 2, 120 - h), (x + 8, 122)]), ICE[1:5], 4, DEEP)
    yy, xx = np.mgrid[0:CELL, 0:CELL].astype(float)
    dx, dy = (xx - 64) / 25, (yy - 88) / 35
    mask = np.hypot(dx * (1 - .22 * dy), dy) <= 1
    rnd = random.Random(8)                  # Facets: every spot takes the tone of the nearest cut
    cuts = [(rnd.uniform(-1, 1), rnd.uniform(-1, 1)) for _ in range(26)]
    near = np.argmin([np.hypot(dx - a, dy - b) for a, b in cuts], 0)
    tone = np.array([rnd.uniform(-1, 1) for _ in cuts])[near]
    shaded(img, mask, ICE[1:], 14, DEEP, tone, .13, .06)
    d = ImageDraw.Draw(img)
    d.line(((50, 72), (54, 64), (60, 59)), fill=ICE[6] + (255,), width=2)
    if cracked:
        for pts in (((50, 64), (59, 74), (53, 85), (65, 96), (59, 112)), ((59, 74), (72, 72), (81, 83)), ((65, 96), (79, 99), (85, 108)), ((53, 85), (43, 90))):
            d.line(pts, fill=ICE[0] + (255,), width=5)
            d.line(pts, fill=ICE[5] + (255,), width=3)
            d.line(pts, fill=ICE[6] + (255,), width=1)
    for x, h, lean, seed in ((44, 17, -5, 5), (84, 18, 5, 6), (56, 12, -1, 7), (71, 13, 2, 8)):
        shaded(img, polygon([(x - 8, 123), (x + lean, 123 - h), (x + 8, 123)]), ICE[2:6], 3, DEEP)
    return img


PHOENIX = ["flyA", "flyB", "flyC", "dive", "cast", "egg", "eggCracked"]
DRAW["phoenix"] = lambda: sheet("icePhoenix", PHOENIX, lambda f: egg(f == "eggCracked") if f.startswith("egg") else bird(f))


# ---- The beetle: a horned one, two steps and two kicks, a shell color per row
B_W, B_H = 28, 18           # 14 by 9 at the 16 pixel layout
B_OUT = (24, 18, 26, 255)
B_LEG, B_KNEE = (44, 32, 38, 255), (96, 70, 70, 255)
HORN = [(70, 52, 60, 255), (132, 104, 100, 255), (206, 180, 156, 255)]
SHELLS = [                  # Dark to light: plains, desert, snow
    [(84, 16, 34), (136, 28, 42), (186, 50, 50), (232, 96, 70), (255, 186, 146)],
    [(14, 42, 78), (22, 74, 116), (36, 114, 152), (74, 172, 190), (182, 240, 232)],
    [(48, 38, 96), (74, 62, 140), (110, 98, 184), (160, 150, 222), (226, 224, 252)],
]


def beetle(shell, step, flipped):
    img = Image.new("RGBA", (B_W, B_H))
    d = ImageDraw.Draw(img)
    px = img.load()
    for i, x in enumerate((5, 10, 15)):     # Legs with a knee, every other one a step ahead
        lean = 1 if (i + step) % 2 == 0 else -1
        d.line((x + 1, 12, x + 1 + lean, 14), fill=B_KNEE)
        d.rectangle((x + 1 + lean, 14, x + 2 + lean, 15), fill=B_KNEE)
        d.rectangle((x + 1 + lean * 2, 16, x + 2 + lean * 2, 17), fill=B_LEG)
    cx, base, rx, ry = 9, 13, 9.4, 11.2   # The shell
    inside = lambda x, y: y <= base and ((x - cx) / rx) ** 2 + ((y - base) / ry) ** 2 <= 1
    for y in range(B_H):
        for x in range(B_W):
            if inside(x, y):
                edge = y == base or not (inside(x - 1, y) and inside(x + 1, y) and inside(x, y - 1))
                u, v = (x - cx) / rx, (y - base) / ry
                light = .16 - u * .25 - v * .72
                groove = (x + int(v * 3)) % 5 == 1 and v > -.8      # Ridges along the shell
                px[x, y] = B_OUT if edge else shell[max(0, min(4, int(light * 5) - groove))] + (255,)
    d.line((5, 6, 7, 5), fill=(255, 255, 255, 255))
    for y in range(5, 14):                  # The plate behind its head
        for x in range(16, 23):
            r = ((x - 18) / 4.4) ** 2 + ((y - 9.4) / 4.5) ** 2
            if r <= 1:
                px[x, y] = B_OUT if r > .72 else shell[3 if y < 8 else 2 if y < 10 else 1] + (255,)
    px[17, 7] = px[18, 7] = shell[4] + (255,)
    for y in range(7, 14):                  # The head
        for x in range(20, 26):
            r = ((x - 22.3) / 2.9) ** 2 + ((y - 10.5) / 2.9) ** 2
            if r <= 1:
                px[x, y] = B_OUT if r > .6 else (78, 58, 68, 255)
    px[23, 10] = (255, 236, 160, 255)
    px[23, 11] = (240, 160, 70, 255)
    for x, y, c in ((24, 8, 0), (25, 8, 0), (25, 7, 1), (26, 7, 0), (26, 6, 1), (27, 6, 0), (26, 5, 1), (27, 5, 1), (27, 4, 2), (27, 3, 2), (26, 4, 1)):
        px[x, y] = HORN[c]                  # Its horn, curved up
    px[25, 12], px[26, 12], px[26, 13] = B_OUT, HORN[0], HORN[0]
    if flipped:
        turned = img.transpose(Image.FLIP_TOP_BOTTOM)
        img = Image.new("RGBA", (B_W, B_H))
        img.alpha_composite(turned.crop((0, 0, B_W, B_H - 2)), (0, 2))      # Resting on its shell
        # its belly shows between the legs
        ImageDraw.Draw(img).line((2, 6, 18, 6), fill=(150, 112, 92, 255))
    return img


def beetles():
    img = Image.new("RGBA", ((B_W + GAP) * 4, (B_H + GAP) * len(SHELLS)))
    for r, shell in enumerate(SHELLS):
        for c, (step, flipped) in enumerate(((0, False), (1, False), (0, True), (1, True))):
            img.alpha_composite(beetle(shell, step, flipped), (c * (B_W + GAP), r * (B_H + GAP)))
    img.save(ART + "beetle.png")


DRAW["beetle"] = beetles

if __name__ == "__main__":
    for name in sys.argv[1:] or DRAW:
        DRAW[name]()
