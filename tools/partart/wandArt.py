"""Draws every rod, the wooden, cactus and horn ones and the bosses'(edit the pngs by hand after): <rod>.png in the folder given, sized and socketed like animations/toolSprites
says, so in assets/art32/tools they are drawn over the packed sheet. Leave the cores solid, the game cuts their holes.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow: wandArt.py assets/art32/tools [name ...]"""
import math, os, random, sys
from PIL import Image

LINE = (26, 20, 28)
OAK = [(58, 34, 22), (92, 56, 32), (132, 84, 46), (172, 118, 66), (212, 164, 102)]
PINE = [(58, 24, 20), (96, 42, 30), (136, 66, 42), (178, 98, 60), (218, 146, 96)]
CACTUS = [(22, 58, 36), (36, 92, 46), (58, 130, 58), (96, 172, 76), (160, 214, 110)]
HORN = [(112, 92, 142), (158, 140, 186), (204, 194, 222), (234, 230, 244), (255, 255, 255)]
SILVER = [(58, 62, 80), (100, 108, 130), (150, 160, 180), (200, 210, 224), (246, 250, 255)]
GOLD = [(108, 64, 22), (172, 112, 32), (226, 172, 58), (255, 222, 122), (255, 248, 204)]
LEATHER = [(44, 26, 26), (74, 42, 36), (108, 64, 48), (146, 94, 66), (186, 134, 96)]
LEAF = [(30, 74, 34), (48, 112, 44), (80, 154, 58), (126, 196, 78), (180, 228, 116)]
RED = [(66, 16, 22), (112, 28, 32), (160, 44, 42), (206, 78, 62), (246, 142, 110)]
STEEL = [(38, 44, 60), (78, 88, 110), (126, 138, 160), (182, 192, 208), (240, 246, 252)]
OBSIDIAN = [(22, 16, 34), (42, 30, 62), (70, 52, 100), (118, 92, 156), (196, 176, 228)]
LAVA = [(140, 34, 10), (212, 70, 16), (255, 130, 34), (255, 196, 76), (255, 244, 180)]
GLASS = [(104, 82, 48), (152, 126, 78), (204, 180, 122), (238, 222, 172), (255, 252, 230)]
SPARK = [(150, 104, 14), (224, 164, 30), (255, 220, 66), (255, 244, 160), (255, 255, 255)]
FEATHER = [(22, 58, 108), (40, 100, 164), (78, 154, 216), (142, 208, 244), (234, 250, 255)]
ICE = [(58, 128, 184), (104, 176, 220), (160, 218, 246), (212, 242, 255), (255, 255, 255)]
BONE = [(96, 92, 58), (146, 142, 96), (198, 196, 146), (230, 230, 190), (255, 255, 236)]
VENOM = [(36, 78, 26), (66, 128, 34), (118, 190, 52), (178, 234, 96), (240, 255, 196)]
PINK = [(120, 34, 78), (184, 58, 112), (232, 98, 146), (255, 156, 184), (255, 224, 226)]


class Pic:
    def __init__(self, w, h):
        self.w, self.h, self.px = w, h, {}

    def dot(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[x, y] = c

    def tube(self, points, thick, pal, mark=None):
        """A round stroke along points, lit from above and the left. thick: half its width at each point(or one number).
        mark(along, across) moves the shade: along in pixels from the start, across -1 to 1"""
        if not isinstance(thick, (list, tuple)):
            thick = [thick] * len(points)
        runs, total = [], 0
        for a, b, ta, tb in zip(points, points[1:], thick, thick[1:]):
            n = math.hypot(b[0] - a[0], b[1] - a[1]) or .01
            runs.append((a, b, ta, tb, n, total))
            total += n
        for y in range(self.h):
            for x in range(self.w):
                best = None
                for a, b, ta, tb, n, start in runs:
                    k = max(0, min(1, ((x + .5 - a[0]) * (b[0] - a[0]) + (y + .5 - a[1]) * (b[1] - a[1])) / n / n))
                    dx, dy = x + .5 - a[0] - k * (b[0] - a[0]), y + .5 - a[1] - k * (b[1] - a[1])
                    half = ta + (tb - ta) * k
                    d = math.hypot(dx, dy) / max(half, .3)
                    if best is None or d < best[0]:
                        best = (d, dx / max(half, .3), dy / max(half, .3), start + k * n)
                if best[0] <= 1:
                    lit = -(best[1] * .4 + best[2] * .92)
                    s = 2 + lit * 1.9 + (mark(best[3], best[2]) if mark else 0)
                    self.dot(x, y, pal[max(0, min(4, int(s + .5)))])

    def ring(self, cx, cy, r, half, pal, mark=None, a0=0., a1=2 * math.pi):
        """A bent tube around a core, its inside dark and its rim catching the light"""
        n = 26
        self.tube([(cx + r * math.cos(a0 + (a1 - a0) * i / n), cy + r * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)], half, pal, mark)

    def gem(self, x, y, pal):
        for dx, dy, i in ((0, -1, 3), (-1, 0, 3), (0, 0, 4), (1, 0, 1), (0, 1, 1)):
            self.dot(int(x) + dx, int(y) + dy, pal[i])

    def leaf(self, x, y, dx, dy, n=5):
        for i in range(n):
            w = 1 if i in (0, n - 1) else 2
            for k in range(-w + 1, w):
                self.dot(int(x + dx * i - dy * k), int(y + dy * i + dx * k), LEAF[4 if k < 0 else 2 if k == 0 else 1])

    def image(self):
        im = Image.new("RGBA", (self.w, self.h))
        for (x, y), c in self.px.items():
            im.putpixel((x, y), c + (255,))
        for y in range(self.h):
            for x in range(self.w):
                if (x, y) not in self.px and any((x + a, y + b) in self.px for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    im.putpixel((x, y), LINE + (255,))
        return im


def bark(seed, amount=.9):
    r = random.Random(seed)
    lines = [(r.uniform(0, 128), r.uniform(4, 12), r.uniform(-.7, .8)) for _ in range(34)]
    return lambda a, v: -amount if any(s <= a <= s + n and abs(v - at) < .28 for s, n, at in lines) else 0


def wrap(step, deep=1.5):
    """A cord or strap wound around"""
    return lambda a, v: -deep if (a + v * 1.6) % step < 1.1 else .35


def twist(a, v):
    return -1.5 if (a - v * 3.2) % 7 < 1.4 else .5 if (a - v * 3.2) % 7 < 3 else 0


# Wands: 64 x 22, the core at x 52
def oak():
    p = Pic(64, 22)
    p.tube([(5, 11), (20, 11), (30, 9.6), (37, 9), (46, 9)], [3.2, 2.9, 2.5, 2.3, 3], OAK, bark(3))
    p.tube([(29, 10), (31, 14), (34, 15.5)], [1.5, 1.1, .6], OAK)      # A broken off twig
    p.tube([(10, 11), (19, 11)], 3.6, LEATHER, wrap(3))
    p.tube([(5.4, 11), (6, 11)], 4.2, OAK)
    p.ring(52, 9, 6.9, 1.7, OAK, bark(8, .7))
    p.tube([(41, 9), (45, 14), (51, 17.6), (57, 16.4), (61, 12)], [1.8, 1.7, 1.5, 1.2, .7], OAK)       # Roots growing round it
    p.tube([(42, 9), (46, 3.6), (52, 1.6), (58, 2.6), (62, 6)], [1.7, 1.5, 1.2, 1, .6], OAK)
    p.leaf(39, 6, .8, -.7, 5)
    p.leaf(35, 16, .9, .4, 4)
    return p


def pine():
    p = Pic(64, 22)
    p.tube([(4, 11), (44, 11)], [2.7, 2], PINE, bark(5, .6))
    p.tube([(9, 11), (21, 11)], 3.4, SILVER, lambda a, v: -1.9 if (a + v * 2) % 3.5 < 1.6 else 0)      # Wire
    p.tube([(5.2, 11), (5.8, 11)], 4, SILVER)
    p.gem(5, 11, PINK)
    for x in (23, 26):
        p.tube([(x, 7.8), (x, 14.2)], .8, SILVER)
    p.tube([(39, 11), (44, 11)], [2.6, 4.4], SILVER)
    p.ring(52, 11, 6.9, 1.5, SILVER)
    for s in (-1, 1):                       # A crown of claws
        p.tube([(43, 11 + s * 3), (47, 11 + s * 8), (53, 11 + s * 9.2), (59, 11 + s * 7.6), (62.5, 11 + s * 3.6)], [1.6, 1.5, 1.3, 1.1, .6], SILVER)
        p.dot(47, int(11 + s * 8), SILVER[4])
    p.gem(41, 11, PINK)
    return p


def cactus():
    p = Pic(64, 22)
    ribs = lambda a, v: -.9 if abs(abs(v) - .45) < .2 else .3
    for a, b, half in ((1.5, 14, 3.6), (16, 29, 3.3), (31, 43, 3)):
        p.tube([(a + half - 1, 11), (b - half + 1, 11)], half, CACTUS, ribs)
    for x in (15, 30):
        p.tube([(x - 1, 11), (x + 1, 11)], 1.8, CACTUS, lambda a, v: -1)
    p.ring(52, 11, 7.2, 2.1, CACTUS)
    for i in range(10):                     # Spines around the bulb
        a = i / 10 * 2 * math.pi + .3
        if abs(math.cos(a) + 1) > .15:
            x, y = 52 + 9.2 * math.cos(a), 11 + 9.2 * math.sin(a)
            p.dot(int(x), int(y), (250, 244, 206))
            p.dot(int(52 + 10.2 * math.cos(a)), int(11 + 10.2 * math.sin(a)), (222, 206, 150))
    for x in (6, 11, 20, 25, 35, 40):
        for s in (-1, 1):
            y = 11 + s * (4 if x < 14 else 3.7)
            p.dot(x, int(y), (250, 244, 206))
            p.dot(x + 1, int(y + s), (222, 206, 150))
    for a in range(5):                      # A flower where the bulb grows on
        p.gem(43 + 2.2 * math.cos(a * 1.257), 6.6 + 2.2 * math.sin(a * 1.257), PINK)
    p.dot(43, 6, GOLD[3]); p.dot(42, 6, GOLD[4]); p.dot(43, 7, GOLD[2])
    return p


def horn():
    p = Pic(64, 22)
    p.tube([(6, 11), (46, 11)], [4, 2.2], HORN, twist)
    p.tube([(5.6, 11), (6.4, 11)], 4.4, GOLD)
    p.tube([(18, 6.6), (18, 15.4)], 1.1, GOLD)
    p.tube([(39, 11), (45, 11)], [2.8, 4.6], GOLD)
    p.ring(52, 11, 6.9, 1.6, GOLD)
    for s in (-1, 1):                       # Petals
        p.tube([(44, 11 + s * 3), (47, 11 + s * 8.4), (53, 11 + s * 9.4), (57, 11 + s * 8.6)], [1.8, 1.6, 1.3, .7], GOLD)
        p.tube([(57, 11 + s * 6), (62.5, 11 + s * 5)], [1.5, .6], GOLD)
    p.tube([(59, 11), (63, 11)], [1.4, .6], GOLD)
    p.gem(42, 11, [(60, 40, 120), (90, 70, 180), (130, 110, 230), (180, 170, 255), (240, 240, 255)])
    return p


# Staves: 128 x 30, the cores at x 104 and 120, the hand at 94
def frame(p, pal, mark=None):
    p.ring(104, 15, 7, 1.7, pal, mark)
    p.ring(119.6, 15, 6.1, 1.2, pal, mark)


def largeOak():
    p = Pic(128, 30)
    p.tube([(4, 15), (24, 17), (47, 14), (71, 16), (95, 15)], [1.8, 2.6, 2.8, 3.1, 3.8], OAK, bark(12))
    p.tube([(45, 14.5), (49, 9.5), (54, 8)], [1.8, 1.3, .7], OAK)
    p.tube([(68, 16), (72, 21), (76, 22)], [1.7, 1.2, .7], OAK)
    p.tube([(84, 15.4), (94, 15)], 4.2, LEATHER, wrap(3.2))
    frame(p, OAK, bark(9, .6))
    for s in (-1, 1):                       # The branch forks around both
        p.tube([(95, 15 + s * 2), (99, 15 + s * 9), (107, 15 + s * 11.6), (117, 15 + s * 10.8), (125, 15 + s * 12.6)], [2.4, 2.1, 1.8, 1.4, .7], OAK, bark(20 + s, .7))
    p.leaf(53, 6, .9, -.4, 5); p.leaf(75, 23, .9, .4, 5); p.leaf(97, 4, -.8, -.5, 5); p.leaf(113, 27, .8, .4, 4)
    return p


def largePine():
    p = Pic(128, 30)
    p.tube([(4, 15), (97, 15)], [2.4, 2.8], PINE, bark(14, .6))
    p.tube([(2, 15), (9, 15)], [.8, 3.4], SILVER)
    for x in (24, 52, 80):
        p.tube([(x - 1.5, 15), (x + 1.5, 15)], 3.6, SILVER)
        p.tube([(x, 11), (x, 19)], .7, SILVER)
    p.tube([(83, 15), (94, 15)], 3.5, LEATHER, wrap(3.2))
    p.tube([(93, 15), (97, 15)], [3.2, 5], SILVER)
    frame(p, SILVER)
    for s in (-1, 1):
        p.tube([(96, 15 + s * 4), (98, 15 + s * 11), (106, 15 + s * 11.5), (116, 15 + s * 10.4), (124, 15 + s * 11.6), (127, 15 + s * 8)], [1.8, 1.7, 1.5, 1.3, 1.1, .5], SILVER)
        p.tube([(112, 15 + s * 5), (112, 15 + s * 13.4)], [1.2, .6], SILVER)
        p.gem(112, 15 + s * 10, PINK)
    return p


def largeCactus():
    p = Pic(128, 30)
    ribs = lambda a, v: -.9 if abs(abs(v) - .42) < .18 else .3
    p.tube([(4, 15), (96, 15)], [3, 3.9], CACTUS, ribs)
    p.tube([(50, 14), (54, 7), (60, 5), (68, 5)], [2.4, 2.3, 2.2, 2], CACTUS, ribs)        # An arm
    p.tube([(83, 15), (94, 15)], 4.3, LEATHER, wrap(3.2))
    p.ring(104, 15, 7.4, 2.1, CACTUS); p.ring(119.6, 15, 6.1, 1.2, CACTUS)
    for s in (-1, 1):
        p.tube([(96, 15 + s * 3), (100, 15 + s * 10), (110, 15 + s * 11), (119, 15 + s * 10.6)], [2.4, 2.4, 2.1, 1.6], CACTUS, ribs)
    r = random.Random(4)
    for x in list(range(9, 82, 6)) + [100, 106, 112, 118]:
        for s in (-1, 1):
            if x == 57 and s < 0:
                continue
            y = 15 + s * (13.2 if x > 98 else 4.2 + x / 100)
            p.dot(x, int(y), (250, 244, 206))
            p.dot(x + r.choice((0, 1)), int(y + s), (222, 206, 150))
    for a in range(5):
        p.gem(69.5 + 2.2 * math.cos(a * 1.257), 5.5 + 2.2 * math.sin(a * 1.257), PINK)
    p.dot(69, 5, GOLD[3]); p.dot(68, 5, GOLD[4]); p.dot(69, 6, GOLD[2])
    return p


def largeHorn():
    p = Pic(128, 30)
    p.tube([(2, 15), (96, 15)], [.8, 4.4], HORN, lambda a, v: twist(a * .85, v))
    for x in (30, 62):
        p.tube([(x, 11.6 - x / 60), (x, 18.4 + x / 60)], 1.1, GOLD)
    p.tube([(84, 15), (93, 15)], 4.5, [(40, 28, 70), (62, 46, 108), (92, 70, 150), (130, 104, 192), (176, 154, 228)], wrap(3.2))
    p.tube([(93, 15), (97, 15)], [4, 5.4], GOLD)
    frame(p, GOLD)
    for s in (-1, 1):                       # Wings of gold
        for reach, out in ((110, 9.6), (118, 11.4), (125, 12.6)):
            p.tube([(96, 15 + s * 4), (101, 15 + s * (out - 1.4)), (reach, 15 + s * out)], [1.8, 1.4, .5], GOLD)
    p.gem(112, 6, PINK); p.gem(112, 24, PINK)
    return p


# The bosses' rods. The parts both sizes share take the middle row
def both(points, cy):
    """The same line over and under the middle"""
    return points, [(x, 2 * cy - y) for x, y in points]


def band(p, x0, x1, cy, half, step, pal, lean=3):
    """A ribbon wound around a shaft, shaded like the shaft"""
    for y in range(int(cy - half), int(cy + half) + 1):
        for x in range(int(x0), int(x1)):
            v = (y + .5 - cy) / half
            if (x, y) in p.px and abs(v) <= 1 and (x + v * lean) % step < 2.4:
                p.dot(x, y, pal[max(0, min(4, int(2.6 - v * 1.9)))])


def lancewood(p, cy, cores, big):
    """The Knight Lord's lance cut down: lacquered wood, a gold ribbon, a steel guard and spear points around the core"""
    end = cores[0] - 8
    p.tube([(5, cy), (end, cy)], [2.8, 3 if big else 2.5], RED)
    band(p, 22 if big else 20, end - 4, cy, 3, 9, GOLD)
    p.tube([(84, cy), (94, cy)] if big else [(8, cy), (18, cy)], 3.6, LEATHER, wrap(3.2))
    p.tube([(5, cy), (6, cy)], 3.8, STEEL)
    p.gem(5, cy, GOLD)
    p.tube([(end - 4, cy), (end + 1, cy)], [2.6, 5.4], STEEL)
    for x, r, half in ((cores[0], 6.9, 1.6), (cores[-1] - .4, 6.1, 1.2))[:len(cores)]:
        p.ring(x, cy, r, half, STEEL)
    if big:
        lines = both([(94, cy - 4), (98, cy - 10), (108, cy - 11.6), (118, cy - 10.6)], cy) + both([(117, cy - 10.6), (126.5, cy - 8.6)], cy)
        for y in range(5):                  # His banner under the head
            for x in range(66 + y, 80 - (y > 2) * 2):
                p.dot(x, int(cy) + 4 + y, RED[3 if x < 70 + y else 2 if y < 3 else 1])
        p.tube([(66, cy + 3.4), (81, cy + 3.4)], .8, GOLD)
    else:
        lines = both([(43, cy - 3), (47, cy - 8.2), (53, cy - 9.2), (58, cy - 8)], cy) + both([(57, cy - 8), (62.6, cy - 4.4)], cy)
    for i, l in enumerate(lines):
        p.tube(l, [1.9] * (len(l) - 1) + [1.2] if i < 2 else [1.9, .4], STEEL if i < 2 else GOLD)


def obsidian(p, cy, cores, big):
    """Black glass broken into blades, with lava still running in its cracks"""
    r, end = random.Random(5), cores[0] - 7
    n = 11 if big else 5
    pts = [(3 + (end - 3) * i / n, cy + (1.1 if i % 2 else -1.1) * (0 < i < n)) for i in range(n + 1)]
    p.tube(pts, [1.2 if big else 2.6] + [3.9 if i % 2 else 2.9 for i in range(1, n)] + [3.4], OBSIDIAN, lambda a, v: -1 if (a + v * 5) % 9 < 1.2 else .7 if (a + v * 5) % 9 < 3.4 else 0)
    for i in range(2, n, 2):                # Splinters
        s = 1 if i % 4 else -1
        p.tube([(pts[i][0], cy + s * 2), (pts[i][0] + 5, cy + s * 6.4)], [2, .4], OBSIDIAN)
    for x, rr, half in ((cores[0], 7.1, 1.9), (cores[-1] - .4, 6.1, 1.2))[:len(cores)]:
        p.ring(x, cy, rr, half, OBSIDIAN)
    if big:
        spikes = (((97, 5), (103, 13.4)), ((103, 7), (112, 13.6)), ((111, 6.5), (119, 12.8)), ((117, 6), (126.5, 10.6)))
    else:
        spikes = (((43, 3), (47, 10)), ((47, 6), (54, 10)), ((54, 6.6), (62.5, 8)))
    for (x0, d0), (x1, d1) in spikes:
        for s in (-1, 1):
            p.tube([(x0, cy + s * d0), (x1, cy + s * d1)], [2.3, .4], OBSIDIAN)
    crack = [(6, cy)]
    while crack[-1][0] < end - 3:
        crack.append((crack[-1][0] + r.uniform(3, 5), cy + r.uniform(-1.9, 1.9)))
    for i, (a, b) in enumerate(zip(crack, crack[1:])):
        if i % 4 != 3:                      # It cools over in places
            p.tube([a, b], .62, [LAVA[2]] * 4 + [LAVA[3]])
            p.dot(int(b[0]), int(b[1]), LAVA[4 if i % 4 == 1 else 3])
    for x in cores[:1]:                     # It wells up around the core
        for a in range(0, 360, 24):
            if a % 72 != 0:
                p.dot(int(x + 7.6 * math.cos(math.radians(a))), int(cy + 7.6 * math.sin(math.radians(a))), LAVA[2 if a % 48 else 3])


def fulgurite(p, cy, cores, big):
    """Sand the lightning turned to glass, in the shape of the bolt, which still runs inside"""
    end = cores[0] - 7
    n = 12 if big else 6
    path = [(3 + (end - 3) * i / n, cy + (2.3 if i % 2 else -2.3) * (0 < i < n)) for i in range(n + 1)]
    for i in range(1, n - 1):
        if i % 3 == 1 or big and i % 3 == 2:
            s = 1 if i % 2 else -1
            x, y = path[i]
            p.tube([(x, y), (x + 3, y + s * 3.4), (x + 7, y + s * 4)], [1.6, 1.2, .5], GLASS)
    p.tube(path, 2.5, GLASS)
    for x, r, half in ((cores[0], 6.9, 1.6), (cores[-1] - .4, 6.1, 1.2))[:len(cores)]:
        p.ring(x, cy, r, half, GLASS)
    if big:
        forks = both([(94, cy - 2), (97, cy - 9), (102, cy - 8.4), (106, cy - 12.4), (113, cy - 9.6), (117, cy - 12.6), (126.5, cy - 10)], cy)
    else:
        forks = both([(42, cy - 2), (45, cy - 8), (49, cy - 7.6), (53, cy - 9.8), (57, cy - 7.8), (62.5, cy - 8.4)], cy)
    for fork in forks:
        p.tube(fork, [2] + [1.7] * (len(fork) - 2) + [.5], GLASS)
        p.tube(fork[:-1], .5, [SPARK[2]] * 5)
    p.tube(path, .8, [SPARK[1], SPARK[2], SPARK[2], SPARK[3], SPARK[3]])
    for x, y in path[1:-1] + [f[3] for f in forks]:
        p.gem(x, y, [SPARK[2], SPARK[2], SPARK[3], SPARK[3], SPARK[4]])


def phoenix(p, cy, cores, big):
    """A tail feather on a frozen quill, smaller ones closed around the core, ice at their tips"""
    end = cores[0] - 6
    start, reach = (20, 10.5) if big else (17, 7.6)
    x, i = end, 0
    while x > start:                        # Barbs, from the head back so each lies over the next
        k = (x - start) / (end - start)
        tall = reach * math.sin(math.pi * min(1, .16 + k * .78)) * (.72 if i % 5 == 4 else 1)
        for s in (-1, 1):
            p.tube([(x, cy), (x - tall * .55, cy + s * tall * .62), (x - tall * 1.05, cy + s * tall)], [1.3, 1.2, .5], FEATHER, lambda a, v, i=i: .6 if i % 2 else -.5)
            if tall > 4:
                p.dot(int(x - tall * 1.05), int(cy + s * tall), ICE[4 if s < 0 else 3])
        x, i = x - 2, i + 1
    p.tube([(3, cy), (end, cy)], [1.1, 2], ICE)
    p.tube([(84, cy), (94, cy)] if big else [(8, cy), (15, cy)], 2.9, STEEL, wrap(3))
    for x, r, half in ((cores[0], 6.9, 1.6), (cores[-1] - .4, 6.1, 1.2))[:len(cores)]:
        p.ring(x, cy, r, half, ICE)
    if big:
        plumes = ((96, 4, 100, 11, 110, 13.4), (99, 6, 106, 10.6, 119, 12.4), (106, 7, 114, 9.6, 126.5, 9.4))
    else:
        plumes = ((43, 3, 46, 9, 53, 10), (46, 6, 52, 9, 58, 9.4), (51, 7, 57, 7.8, 62.6, 5.4))
    for x0, d0, x1, d1, x2, d2 in plumes:
        for s in (-1, 1):
            p.tube([(x0, cy + s * d0), (x1, cy + s * d1), (x2, cy + s * d2)], [1.5, 2, .4], FEATHER)
            p.dot(int(x2) - 1, int(cy + s * d2), ICE[4])


def toadbone(p, cy, cores, big):
    """Leg bones tied end to end with sinew, a toad's jaws open around the core, venom dripping from them"""
    end = cores[0] - 8
    joints = [5, 33, 61, end] if big else [5, 24, end]
    for a, b in zip(joints, joints[1:]):
        p.tube([(a, cy), (a + 6, cy), (b - 6, cy), (b, cy)], [3, 1.9, 1.9, 3], BONE)
        p.tube([(a + 7, cy + .4), (b - 7, cy + .4)], .5, [VENOM[1]] * 3 + [VENOM[2]] * 2)
        for x in (a, b):
            for s in (-1, 1):
                p.tube([(x - .5, cy + s * 2.3), (x + .5, cy + s * 2.3)], 2.3, BONE)
    for x in joints[1:-1]:
        p.tube([(x - 2.4, cy), (x + 2.4, cy)], 3.7, LEATHER, wrap(2.6))
    if big:
        p.tube([(84, cy), (93, cy)], 3.7, LEATHER, wrap(3.2))
    for x, r, half in ((cores[0], 6.9, 1.6), (cores[-1] - .4, 6.1, 1.2))[:len(cores)]:
        p.ring(x, cy, r, half, BONE)
    if big:
        jaw, teeth = [(94, cy - 3), (98, cy - 10), (109, cy - 12.2), (120, cy - 11.4), (126.5, cy - 8.4)], (102, 107, 112, 117, 122)
    else:
        jaw, teeth = [(42, cy - 3), (46, cy - 7.8), (53, cy - 9.2), (59, cy - 7.4), (62.6, cy - 4.4)], (58, 61)
    for i, side in enumerate(both(jaw, cy)):
        p.tube(side, [2.4, 2.3, 1.9, 1.5, .6], BONE)
        s = -1 if i == 0 else 1
        for x in teeth:
            d = 9 if big else 5.6 if x < 60 else 3.6
            p.dot(x, int(cy + s * d), BONE[4]); p.dot(x, int(cy + s * (d - 1)), BONE[3])
    ex, ey = (99, cy - 9.6) if big else (47, cy - 7.4)
    p.gem(ex, ey, VENOM)                    # Its eye
    for x, y in (((104, cy + 12), (115, cy + 12)) if big else ((52, cy + 9), (45, cy + 7))):
        p.dot(int(x), int(y), VENOM[3]); p.dot(int(x), int(y) + 1, VENOM[2])


def sized(look, big):
    p = Pic(128, 30) if big else Pic(64, 22)
    look(p, 15 if big else 11, (104, 120) if big else (52,), big)
    return p


RODS = {"OakRod": oak, "PineRod": pine, "CactusRod": cactus, "UnicornHornRod": horn,
    "LargeOakRod": largeOak, "LargePineRod": largePine, "LargeCactusRod": largeCactus, "LargeUnicornHornRod": largeHorn}
for name, look in (("LancewoodRod", lancewood), ("ObsidianRod", obsidian), ("FulguriteRod", fulgurite), ("PhoenixFeatherRod", phoenix), ("ToadboneRod", toadbone)):
    RODS[name] = lambda look=look: sized(look, False)
    RODS["Large" + name] = lambda look=look: sized(look, True)
if __name__ == "__main__":
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    for name, draw in RODS.items():
        if sys.argv[2:] and name not in sys.argv[2:]:
            continue
        draw().image().save(os.path.join(folder, name + ".png"))
