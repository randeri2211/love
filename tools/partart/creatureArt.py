"""Draws the sheets of the Magma Golem, the Storm Elemental, the Ice Phoenix and the beetle(edit the pngs by hand after):
creatures/magmaGolem.png, stormElemental.png, icePhoenix.png and beetle.png in assets/art32. Running it again overwrites
them, name some to draw only those: creatureArt.py golem beetle. Run it from the project folder with a Python that has
Pillow and numpy."""
import math, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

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


def lit_by(img, sources, tint, reach, strength):
    """Everything near the glowing colors catches their light, in three steps"""
    a = np.array(img)
    glow = np.zeros(a.shape[:2], bool)
    for c in sources:
        glow |= (a[..., :3] == c).all(-1) & (a[..., 3] > 0)
    near = np.asarray(Image.fromarray((glow * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(reach)), float) / 255
    near = np.floor(np.minimum(1, near * 2.6) * 4) / 4 * strength
    body = (a[..., 3] > 0) & ~glow
    a[body, :3] = np.minimum(255, a[body, :3] + near[body][:, None] * np.array(tint))
    return Image.fromarray(a)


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


GOLEM = {   # back elbow, back hand, front elbow, front hand, stride, how far it crouches, heat, how far its jaw is open
    "idle": ((20, 78), (26, 106), (92, 84), (90, 111), 0, 0, 1, 0),
    "walkA": ((17, 76), (17, 102), (98, 82), (103, 106), 8, 0, 1, 0),
    "walkB": ((26, 80), (37, 108), (86, 84), (77, 110), -8, -2, 1, 0),
    "raise": ((16, 38), (34, 15), (93, 34), (76, 15), 0, 2, 2, 3),
    "slam": ((20, 94), (32, 115), (102, 94), (106, 115), 0, 13, 2, 4),
    "throw": ((18, 80), (24, 106), (92, 45), (77, 33), 4, 0, 2, 2),
    "erupt": ((17, 66), (17, 92), (100, 78), (110, 98), 0, 4, 3, 6),
    "cracked": ((22, 94), (26, 115), (94, 98), (100, 115), 0, 14, 3, 5),
}


def golem(frame):
    """Hunched over: a hump of rock with spikes, the head low in front of it and arms down to the floor"""
    img = Image.new("RGBA", (CELL, CELL))
    be, bh, fe, fh, stride, low, hot, jaw = GOLEM[frame]
    open_ = frame == "cracked"
    at = lambda points, dx=0, dy=0: [(x + dx, y + dy + low) for x, y in points]
    bs, fs = (33, 52 + low), (74, 58 + low)
    up = frame in ("raise", "throw")
    limb(img, [bs, be, bh], (16, 15), hot)
    slab(img, bs, be, 20, 17, 11, BACK)
    slab(img, be, bh, 17, 25, 12, BACK)
    fist(img, bh[0], bh[1], 13, BACK, hot, frame != "raise")
    hip = 92 + low
    for x, sx, colors, seed in ((44, -stride, BACK, 21), (68, stride, ROCK, 22)):
        foot = x + sx + (3 if colors is ROCK else -3)
        limb(img, [(x, hip), (foot, 118)], (18,), hot)
        if hip < 102:
            slab(img, (x, hip - 3), (foot, 114), 26, 21, seed, colors)
        rock(img, [(foot - 14, 127), (foot - 13, 117), (foot - 6, 111), (foot + 8, 111), (foot + 15, 118), (foot + 19, 127)], seed + 2, colors, 5)
        d = ImageDraw.Draw(img)
        for i in (4, 10):                   # Toes
            d.line((foot + i, 122, foot + i, 126), fill=DARK + (255,))
    for x, y, h, lean, seed in ((27, 40, 21, -14, 31), (37, 32, 25, -13, 32), (50, 27, 23, -8, 33), (63, 29, 16, -2, 34)):
        rock(img, at([(x - 7, y + 10), (x + lean - 1, y - h), (x + 8, y + 7)]), seed, BACK, 5, .1)
        crack(img, at([(x + lean * .5, y - h * .45), (x + lean * .15, y - h * .1), (x, y + 6)]), hot - 1)
    # The magma of its body, then the plates over it
    limb(img, at([(52, 50), (56, 88)]), (44,), hot)
    limb(img, at([(66, 48), (86, 44)]), (20,), hot)                         # Its neck
    rock(img, at([(37, 88), (54, 94), (74, 88), (72, 101), (56, 108), (41, 102)]), 41)
    rock(img, at([(36, 74), (53, 79), (53, 90), (38, 85)]), 42, ROCK, 4)
    rock(img, at([(57, 80), (77, 75), (76, 85), (58, 91)]), 43, ROCK, 4)
    gap = 7 if open_ else 1 if hot < 2 else 2
    rock(img, at([(30, 52), (44, 48), (56 - gap, 50), (55 - gap, 76), (39, 70), (31, 62)]), 44)
    rock(img, at([(58 + gap, 50), (78, 48), (84, 58), (80, 70), (58 + gap, 77)]), 45)
    # Its hump, in three plates
    rock(img, at([(22, 54), (23, 40), (32, 30), (44, 27), (47, 46), (38, 57)]), 46, ROCK, 8)
    rock(img, at([(46, 27), (60, 24), (73, 30), (74, 45), (60, 52), (48, 46)]), 47, ROCK, 8, .05)
    crack(img, at([(30, 38), (36, 44), (33, 51)]), hot)
    crack(img, at([(56, 31), (61, 38), (57, 46)]), hot)
    if open_:                               # Its heart shows
        d = ImageDraw.Draw(img)
        x, y = 56, 63 + low
        for r, c in ((13, DARK), (12, GLOW[1]), (10, GLOW[2]), (7, GLOW[3]), (4, GLOW[4])):
            d.ellipse((x - r, y - r, x + r, y + r), fill=c + (255,))

    def head():
        hx, hy = (99 if up else 91), 43 + low + (5 if up else 4 if open_ else 0)
        h = lambda points, dy=0: [(hx + x, hy + y + dy) for x, y in points]
        d = ImageDraw.Draw(img)
        d.polygon(h([(-13, 1), (13, 1), (13, 8 + jaw), (-11, 8 + jaw)]), fill=GLOW[1 + (hot > 1)] + (255,))
        d.rectangle(h([(-6, 3), (10, 5 + jaw)]), fill=GLOW[2 + (hot > 1)] + (255,))
        rock(img, h([(-16, 5), (-8, 8), (13, 7), (17, 10), (11, 16), (-5, 17), (-15, 12)], jaw), 51, ROCK, 4, -.03)
        d = ImageDraw.Draw(img)
        for i in (-2, 5, 12):               # Teeth, from below
            d.polygon(h([(i - 2, 9), (i, 4), (i + 2, 9)], jaw), fill=ROCK[4] + (255,), outline=DARK + (255,))
        for x1, x2, y in ((-14, -20, -8), (-5, -13, -13)):                  # Horns, swept back
            rock(img, h([(x1 - 2, y + 6), (x2 - 3, y - 9), (x1 + 6, y)]), 54, BACK, 3, .15)
        rock(img, h([(-17, 4), (-16, -8), (-7, -15), (5, -13), (14, -6), (17, 1), (15, 4), (6, 2), (-6, 3)]), 52, ROCK, 6, .05)
        d = ImageDraw.Draw(img)
        for ex in (1, 10):
            d.polygon(h([(ex - 3, -3), (ex + 3, -2), (ex + 3, 0), (ex - 2, 0)]), fill=GLOW[1 if open_ else 3] + (255,))
            if not open_:
                d.point(h([(ex + 1, -1)]), fill=GLOW[4] + (255,))
        rock(img, h([(-9, -8), (3, -8), (18, -4), (16, -1), (4, -4), (-8, -4)]), 53, ROCK, 2, .14)     # Its brow

    if not up:
        head()
    limb(img, [fs, fe, fh], (18, 18), hot)
    slab(img, fs, fe, 24, 20, 61, ROCK)
    slab(img, fe, fh, 20, 29, 62, ROCK)
    mid = lambda t, dx: (fe[0] + (fh[0] - fe[0]) * t + dx, fe[1] + (fh[1] - fe[1]) * t)
    crack(img, [mid(.25, -4), mid(.45, 3), mid(.65, -2)], hot)
    if up:
        head()
    if frame == "throw":                    # What it is about to throw, over its palm
        x, y = fh[0], 14
        limb(img, [(x - 4, y), (x + 4, y)], (21,), 3)
        rock(img, [(x - 16, y + 4), (x - 12, y - 8), (x - 2, y - 11), (x - 5, y - 1), (x - 3, y + 9)], 71, ROCK, 4)
        rock(img, [(x + 1, y - 11), (x + 12, y - 8), (x + 16, y + 3), (x + 7, y + 2), (x + 2, y - 4)], 72, ROCK, 4)
        rock(img, [(x, y + 1), (x + 6, y + 5), (x + 14, y + 6), (x + 5, y + 12), (x - 1, y + 11)], 73, ROCK, 3)
    fist(img, fh[0], fh[1], 63, ROCK, hot, not up)
    sx, sy = fs[0], fs[1] - (4 if up else 0)
    rock(img, [(sx - 15, sy + 6), (sx - 16, sy - 6), (sx - 7, sy - 15), (sx + 6, sy - 14), (sx + 15, sy - 6), (sx + 17, sy + 5), (sx + 9, sy + 14), (sx - 6, sy + 14)], 64, ROCK, 8, .06)
    crack(img, [(sx - 9, sy - 5), (sx - 1, sy - 1), (sx - 3, sy + 6), (sx + 6, sy + 9)], hot)
    d = ImageDraw.Draw(img)
    if hot > 1:                             # Magma runs out of it
        for x, y, n in ((48, 104, 6), (62, 105, 9), (95, 58 + jaw, 6)):
            d.line((x, y + low, x, min(124, y + low + n)), fill=GLOW[2] + (255,), width=2)
            d.point((x, min(125, y + low + n + 1)), fill=GLOW[3] + (255,))
    return lit_by(img, GLOW, (120, 44, 4), 5, (.55, .75, 1)[hot - 1])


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


def tail(points, r1, r2):
    """A chain of shrinking balls through points, for a wisp torn off a cloud"""
    out, n = [], len(points) - 1
    for i in range(n * 6 + 1):
        k, t = min(n - 1, i // 6), i / 6 - min(n - 1, i // 6)
        (x1, y1), (x2, y2) = points[k], points[k + 1]
        out.append((x1 + (x2 - x1) * t, y1 + (y2 - y1) * t, r1 + (r2 - r1) * i / (n * 6)))
    return out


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
        tip = turn(19, 0, angle + k)
        if dim:
            ImageDraw.Draw(img).line((x, y, x + tip[0] * .8, y + tip[1] * .8), fill=CLOUD[2] + (255,), width=3)
        else:
            bolt(img, (x, y), (x + tip[0], y + tip[1]), seed + int(k * 9), 1, 2)
    puffs(img, [(x - 4, y + 2, 8), (x + 4, y + 2, 8), (x, y - 2, 9)], seed)


def storm(frame):
    """A thunderhead with a cowl and torn wisps streaming behind it"""
    img = Image.new("RGBA", (CELL, CELL))
    dim, dash = frame == "stunned", frame == "dash"
    s = {"hoverA": -1, "hoverB": 1}.get(frame, 0)
    low = 9 if dim else -2 if frame == "cast" else 0
    if dash:
        inside = (((50, 60), (84, 76)),)
        puffs(img, tail([(60, 70), (34, 78), (8, 72)], 14, 1.5) + tail([(56, 58), (28, 54), (6, 60)], 13, 1)
              + tail([(66, 48), (40, 38), (16, 42)], 12, 1), 3, -.16)
        claw(img, 98, 92, .5, 31, False)
        puffs(img, [(84, 86, 9), (72, 78, 12)], 5, -.12)
        puffs(img, [(56, 63, 18), (72, 74, 17), (68, 52, 18), (86, 62, 15)], 7, -.04, inside)
        claw(img, 106, 77, .15, 41, False)
        puffs(img, [(97, 74, 8), (89, 70, 11)], 9, .02)
        hx, hy = 92, 45
        cowl = tail([(hx - 8, hy - 4), (hx - 24, hy - 14), (hx - 42, hy - 12)], 12, 1.5)
    else:
        inside = () if dim else (((44, 60 + low), (64, 74 + low)), ((64, 74 + low), (86, 58 + low)), ((64, 74 + low), (62, 92 + low)))
        whirl(img, [(64 + s * math.sin(i * 1.3) * 4, 123 - i * (5.4 - low * .1), 3 + i * 2.9) for i in range(8)], 1, s, dim)
        hands = {"cast": ((19, 24), (109, 22)), "stunned": ((31, 106), (98, 107))}.get(frame, ((20, 80 + s * 3), (108, 76 - s * 3)))
        angles = {"cast": (-1.9, -1.2), "stunned": (1.7, 1.4)}.get(frame, (1.9, 1.0))
        elbows = {"cast": ((22, 42), (106, 39)), "stunned": ((28, 88), (101, 88))}.get(frame, ((20, 63), (108, 60)))
        # A wisp off its shoulder
        drift = 5 if dim else s * 2
        if frame != "cast":
            puffs(img, tail([(38, 50 + low), (20, 38 + low + drift), (6, 41 + low + drift)], 12, 1), 3, -.2)
        claw(img, hands[0][0], hands[0][1], angles[0], 30, dim)
        puffs(img, tail([(36, 54 + low), elbows[0], hands[0]], 13, 7), 4, -.14)
        puffs(img, [(63, 77 + low, 15), (50, 72 + low, 14), (78, 72 + low, 14), (64, 68 + low, 18)], 6, -.14, inside)
        puffs(img, [(36, 51 + low, 16), (94, 51 + low, 16), (49, 59 + low, 17), (81, 59 + low, 17), (65, 54 + low, 17)], 7, -.03, inside)
        claw(img, hands[1][0], hands[1][1], angles[1], 40, dim)
        puffs(img, tail([(93, 53 + low), elbows[1], hands[1]], 14, 7), 5, .02)
        hx, hy = 68, 34 + low
        cowl = tail([(hx - 8, hy - 3), (hx - 22, hy - 9), (hx - 38, hy - 3 + drift)], 13, 1.5)
    if not dim:                             # The storm in its chest
        for i, (a, b) in enumerate(inside):
            bolt(img, a, b, 13 + i, 2 if i < 2 else 1)
    # Its cowl, a point of cloud behind it, and the dark in it
    puffs(img, cowl + [(hx - 10, hy + 6, 11), (hx + 12, hy + 7, 9), (hx - 5, hy - 5, 14), (hx + 7, hy - 4, 12)], 8, .02)
    if not dim:
        for k in (-15, -2, 12):             # A crown of lightning
            bolt(img, (hx + k * .7, hy - 13), (hx + k * 1.4 - (12 if dash else 0), max(2, hy - 33 + abs(k) * .5)), 16 + k, 1, 3)
    d = ImageDraw.Draw(img)
    d.polygon([(hx - 9, hy + 2), (hx - 4, hy - 7), (hx + 6, hy - 9), (hx + 14, hy - 4), (hx + 17, hy + 5), (hx + 11, hy + 14), (hx - 1, hy + 14), (hx - 8, hy + 9)], fill=NIGHT + (255,))
    for ex, k in ((hx, 1), (hx + 10, -1)):
        y = hy + 3
        if dim:
            d.line((ex - 2, y - 2, ex + 2, y + 2), fill=CLOUD[5] + (255,))
            d.line((ex - 2, y + 2, ex + 2, y - 2), fill=CLOUD[5] + (255,))
        else:
            d.polygon([(ex - 4, y - 2 - k * 2), (ex + 4, y - 2 + k * 2), (ex + 2, y + 2), (ex - 2, y + 2)], fill=SPARK[1] + (255,))
            d.line((ex - 1, y, ex + 1, y), fill=SPARK[3] + (255,))
    return img if dim else lit_by(img, SPARK, (70, 80, 110), 4, .8)


STORM = ["hoverA", "hoverB", "cast", "dash", "stunned"]
DRAW["storm"] = lambda: sheet("stormElemental", STORM, storm)


# ---- The Ice Phoenix: long feathers of ice in three rows, a hooked beak and a tail of streamers
ICE = [(20, 34, 84), (34, 68, 138), (58, 112, 190), (98, 164, 226), (152, 210, 244), (208, 240, 253), (248, 255, 255)]
GOLD = [(128, 74, 30), (206, 142, 58), (250, 212, 122)]
DEEP = (10, 18, 48)
DUSK = [(58, 40, 128), (98, 72, 190), (150, 124, 236)]        # The tips of its long feathers


def feather(img, base, angle, length, width, tone, bend=0, tip=False):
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
    if tip:
        d.polygon(top[5:] + bottom[5:][::-1], fill=DUSK[0] + (255,))
        d.polygon(top[5:] + mid[5:][::-1], fill=DUSK[1] + (255,))
        d.line((top[5], mid[4], bottom[5]), fill=ICE[max(1, tone - 1)] + (255,))
    d.line(top + bottom[::-1] + top[:1], fill=DEEP + (255,))
    d.line(mid[:-1], fill=ICE[min(6, tone + 2)] + (255,))
    if tip:
        d.line(mid[5:-1], fill=DUSK[2] + (255,))


def streamer(img, base, angle, length, wave, tone):
    """A ribbon of the tail: it swings to one side and back, a drop of ice at its end"""
    points = []
    for i in range(25):
        t = i / 24
        x, y = turn(length * t, wave * math.sin(t * 4.2) * (.3 + t), angle)
        points.append((base[0] + x, base[1] + y))
    d = ImageDraw.Draw(img)
    for grow, color in ((1, DEEP), (0, None)):
        for i, (x, y) in enumerate(points):
            r = 3.2 - 1.8 * i / 24 + grow
            c = color or (DUSK[1] if i > 15 else ICE[tone])
            d.ellipse((x - r, y - r, x + r, y + r), fill=c + (255,))
    d.line(points, fill=ICE[min(6, tone + 2)] + (255,))
    x, y = points[-1]
    d.polygon([(x - 6, y), (x, y - 5), (x + 6, y), (x, y + 5)], fill=ICE[2] + (255,), outline=DEEP + (255,))
    d.polygon([(x - 3, y), (x, y - 3), (x + 3, y), (x, y + 3)], fill=ICE[6] + (255,))


def wing(img, root, elbow, wrist, fan, way, size, dim):
    """A wing from root over elbow to wrist: long feathers fan out from the wrist(fan is the angle of the first), shorter
    ones along the arm, small ones over all their roots. way is which way around the fan goes"""
    lerp = lambda a, b, t: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
    for i in range(6, -1, -1):              # Along the arm
        p = lerp(wrist, root, i / 7)
        feather(img, p, fan + way * (.95 + i * .13), size * (.72 - i * .045), 12, 2 + i % 2 - dim, .12 * way)
    for i in range(6, -1, -1):              # The long ones
        feather(img, wrist, fan + way * i * .165, size * (1 - i * .045), 11, 3 + i % 2 - dim, .22 * way, True)
    for i in range(7, -1, -1):              # The rows over them
        p = lerp(wrist, root, i / 8)
        feather(img, p, fan + way * (.35 + i * .13), size * .36, 9, 4 - dim, .1 * way)
    for i in range(6, -1, -1):
        p = lerp(wrist, elbow, i / 6) if i < 4 else lerp(elbow, root, (i - 3) / 4)
        feather(img, p, fan + way * (.45 + i * .1), size * .2, 8, 5 - dim, 0)


def bird(frame):
    img = Image.new("RGBA", (CELL, CELL))
    lift = {"flyA": 8, "flyC": -9}.get(frame, 0)
    cx, cy = {"cast": (63, 80), "dive": (68, 66)}.get(frame, (68, 72 + lift))
    tilt = {"dive": .55, "cast": -.75}.get(frame, -.18)

    def at(x, y):
        a, b = turn(x, y, tilt)
        return cx + a, cy + b
    # The tail: a fan of short feathers, then long ribbons
    sway = {"flyA": 3, "flyC": -3}.get(frame, 0)
    back = math.pi + tilt + (.6 if frame == "cast" else 0)
    for off in (-.42, .42, -.2, .2, 0):
        feather(img, at(-11, 3), back + off, 27, 9, 3, 0, True)
    for off, length, wave in ((-.36, 40, -6), (.36, 38, 6), (0, 47, 5)):
        streamer(img, at(-14, 3), back + off, length, wave + sway, 4)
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
    line = [(-17, 4, 4), (-10, 3, 7.5), (-3, 2, 10), (5, 0, 11), (12, -5, 9.5), (17, -13, 6.5), (18, -22, 5.2), (20, -29, 5.4), (25, -33, 6.5)]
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
    for x, y in ((-6, 5), (0, 8), (1, 1), (7, 4), (7, -4), (12, -1), (13, -8), (17, -13), (-9, 1), (-4, -3)):
        a, b = at(x, y)
        d.arc((a - 4, b - 4, a + 3, b + 3), 20, 150, fill=ICE[3] + (255,))
    # The head: a crown of ice, a hooked beak, a fierce eye in a dark stripe
    hd = lambda points: [at(x + 26, y - 34) for x, y in points]
    for i in range(6):
        feather(img, hd([(-1 - i * 1.6, -4 + i * 1.8)])[0], tilt - 1.7 - i * .27, 23 - i * 2.2, 6, 5 - i % 2, -.35, i % 2 == 0)
    d.polygon(hd([(4, -5), (11, -4), (17, 1), (16, 7), (12, 3), (4, 3)]), fill=GOLD[1] + (255,), outline=DEEP + (255,))
    d.line(hd([(5, -3), (11, -3), (15, 1)]), fill=GOLD[2] + (255,), width=1)
    d.line(hd([(5, 2), (12, 2)]), fill=GOLD[0] + (255,))
    d.polygon(hd([(-7, 1), (0, -3), (6, -2), (1, 3)]), fill=DUSK[0] + (255,))
    x, y = hd([(1, -1)])[0]
    d.rectangle((x - 1, y - 1, x + 1, y), fill=GOLD[2] + (255,))
    d.point((x + 1, y), fill=DEEP + (255,))
    d.line(hd([(-5, -4), (5, -4)]), fill=ICE[6] + (255,), width=1)
    if frame == "cast":                     # Its beak is open
        d.polygon(hd([(4, 4), (11, 9), (4, 7)]), fill=GOLD[0] + (255,), outline=DEEP + (255,))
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
