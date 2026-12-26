# The bosses' cores and motes(items/wandParts), their rods are drawn by wandArt.py. Each is a file of its own in
# assets/art32/tools/ that the game draws over the tools sheet(see ToolLook ownSprites), so they can be edited one by one
# Run from the game folder: python tools/partart/bossParts.py [name ...]   (no names: every one, over the old files)
import math, os, sys
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "art32", "tools")
ONLY = sys.argv[1:]


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


# outline, dark, mid, light, highlight
OBSIDIAN = [rgb(c) for c in ("120c1a", "2a1e3a", "42305a", "6a5088", "b09ad0")]
LAVA = [rgb(c) for c in ("7a1e08", "c8400e", "ff7a1e", "ffb43c", "ffec9a")]
GLASS = [rgb(c) for c in ("4a3a1e", "a08a52", "d0bc80", "eee0b0", "fffbe6")]
SPARK = [rgb(c) for c in ("5a4408", "c8981c", "ffd83a", "fff08a", "ffffff")]
FEATHER = [rgb(c) for c in ("12325a", "2a6aa8", "4a9ad8", "8accf2", "e6f8ff")]
ICE = [rgb(c) for c in ("143a5e", "3a86c0", "6ab8e6", "a8e0fa", "f0fcff")]
SLATE = [rgb(c) for c in ("161a2c", "2e3452", "4a5278", "6e78a0", "aab4d8")]
PEARL = [rgb(c) for c in ("5e4a74", "c79ad8", "ecc8f4", "fbeaff", "ffffff")]
BONE = [rgb(c) for c in ("4a4a2a", "8a8a58", "c0c08a", "e2e2b8", "fbfbe6")]
VENOM = [rgb(c) for c in ("1c3010", "3e7420", "74b832", "b0e65a", "efffc0")]
ROCK = [rgb(c) for c in ("1c0e0c", "3a1c18", "5a2e26", "7a4438", "a86a56")]

WOOD = [rgb(c) for c in ("2a0e0e", "5e1e1c", "8a302a", "ae4a3c", "d87a62")]
GOLD = [rgb(c) for c in ("4a2e08", "a06a18", "d89a2c", "f4c854", "fff0b0")]
STEEL = [rgb(c) for c in ("14161e", "4a5060", "747c90", "a8b0c2", "e8ecf6")]


class Grid:
    def __init__(self, w, h):
        self.w, self.h, self.px = w, h, {}

    def put(self, x, y, c):
        x, y = int(math.floor(x)), int(math.floor(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[x, y] = c

    def stroke(self, points, pal, faceted=False):
        # A round stick through {x, y, radius} points, lit from above. faceted: flat planes instead of round shading
        for y in range(self.h):
            for x in range(self.w):
                best = None
                for (x0, y0, r0), (x1, y1, r1) in zip(points, points[1:]):
                    dx, dy = x1 - x0, y1 - y0
                    n = dx * dx + dy * dy
                    t = 0 if n == 0 else max(0, min(1, ((x + .5 - x0) * dx + (y + .5 - y0) * dy) / n))
                    r = r0 + (r1 - r0) * t
                    ex, ey = x + .5 - x0 - dx * t, y + .5 - y0 - dy * t
                    d = math.hypot(ex, ey) / max(r, .01)
                    if d <= 1 and (best is None or d < best[0]):
                        best = (d, ey / max(r, .01))
                if best:
                    v = best[1]
                    if faceted:
                        c = 3 if v < -.35 else 2 if v < .25 + .3 * ((x // 5) % 2) else 1
                    else:
                        c = 4 if v < -.6 else 3 if v < -.1 else 2 if v < .5 else 1
                    self.put(x, y, pal[c])

    def line(self, points, c):
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
            for i in range(n + 1):
                self.put(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, c)

    def outline(self, c):
        for y in range(self.h):
            for x in range(self.w):
                if (x, y) not in self.px and any(self.px.get(p) not in (None, "edge") for p in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))):
                    self.px[x, y] = "edge"
        for p, v in list(self.px.items()):
            if v == "edge":
                self.px[p] = c

    def save(self, name):
        if ONLY and name not in ONLY:
            return
        im = Image.new("RGBA", (self.w, self.h))
        for p, c in self.px.items():
            im.putpixel(p, c + (255,))
        im.save(os.path.join(OUT, name + ".png"))


# Cores: 14x14, the hole shows the middle 11
def ball(pal, r=6.2):
    g = Grid(14, 14)
    for y in range(14):
        for x in range(14):
            dx, dy = x - 6.5, y - 6.5
            d = math.hypot(dx, dy)
            if d <= r:
                v = (dx + dy) / r + d / r * .35
                g.px[x, y] = pal[4 if v < -.75 else 3 if v < -.1 else 2 if v < .7 else 1]
    return g


g = ball(ROCK)
for crack in ([(2, 5), (5, 6), (6, 9), (9, 11)], [(5, 6), (8, 4), (9, 2)], [(6, 8), (9, 7), (12, 8)]):
    g.line([(x + .5, y + .5) for x, y in crack], LAVA[2])
for x, y in ((5, 6), (6, 7), (6, 8), (8, 7)):
    g.put(x, y, LAVA[4])
g.outline(ROCK[0])
g.save("MagmaticCore")

g = ball(PEARL)         # A pearl with a four pointed star
for i in range(1, 5):
    for dx, dy in ((i, 0), (-i, 0), (0, i), (0, -i)):
        g.put(6.5 + dx, 6.5 + dy, rgb("ffd86a") if i < 4 else rgb("fff2b8"))
for dx in (-1, 0, 1):
    for dy in (-1, 0, 1):
        g.put(6.5 + dx, 6.5 + dy, rgb("ffe89a"))
g.put(6, 6, (255, 255, 255))
g.outline(PEARL[0])
g.save("RadiantCore")

g = ball(SLATE)         # A thundercloud with a bolt in it
for y, xs in enumerate(((8, 9), (7, 8), (6, 7), (5, 6, 7, 8, 9), (7, 8), (6, 7), (5, 6), (5,))):
    for x in xs:
        g.put(x, y + 3, SPARK[3] if x == xs[0] else SPARK[2])
g.outline(SLATE[0])
g.save("StormCore")

g = Grid(14, 14)        # A cut crystal with a snowflake in it
for y in range(14):
    for x in range(14):
        dx, dy = x - 6.5, y - 6.5
        if max(abs(dx) * .87 + abs(dy) * .5, abs(dy)) <= 5.8:
            g.px[x, y] = ICE[3] if dx + dy < -3 else ICE[2] if dx + dy < 4 else ICE[1]
for a in range(0, 180, 60):
    c, s = math.cos(math.radians(a + 90)), math.sin(math.radians(a + 90))
    g.line([(7 - c * 4.4, 7 - s * 4.4), (7 + c * 4.4, 7 + s * 4.4)], ICE[4])
g.put(6, 6, (255, 255, 255))
g.outline(ICE[0])
g.save("FrozenCore")

g = ball(VENOM)         # An eye with a slit
g.line([(3, 7), (11, 7)], VENOM[0])
g.line([(5, 6), (9, 6)], VENOM[0])
g.put(4, 4, VENOM[4])
g.put(5, 4, VENOM[4])
g.put(9, 10, VENOM[3])
g.outline(VENOM[0])
g.save("VenomCore")


# Motes: 10x10
def mote(name, rows, pal):
    g = Grid(10, 10)
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c != ".":
                g.put(x, y, pal[int(c)])
    g.outline(pal[0])
    g.save(name)


mote("RadiantMote", ("..........", "....3.....", "....4.....", "...343....", ".3444443..", "...343....", "....4.....", "....3.....", "..........", ".........."), PEARL)
mote("EmberMote", ("..........", ".....2....", "....22....", "...232.2..", "..23332...", "..234432..", "..244442..", "...2442...", "..........", ".........."), LAVA)
mote("StormMote", ("..........", "......3...", ".....32...", "....32....", "...34442..", ".....32...", "....32....", "...3......", "..........", ".........."), SPARK)
mote("RimeMote", ("..........", "....4.....", "..3.4.3...", "...343....", ".4444444..", "...343....", "..3.4.3...", "....4.....", "..........", ".........."), ICE)
mote("VenomMote", ("..........", "....3.....", "....3.....", "...232....", "...343....", "..23432...", "..24432...", "...232....", "..........", ".........."), VENOM)
mote("BannerMote", ("..........", "..33......", "..3224....", "..32222...", "..322224..", "..3222....", "..32......", "..3.......", "..3.......", ".........."), WOOD)

g = ball(GOLD)          # A gold seal with a shield pressed into it
for y, (a, b) in enumerate(((4, 9), (4, 9), (4, 9), (5, 8), (5, 8), (6, 7))):
    for x in range(a, b + 1):
        g.put(x, y + 4, WOOD[3] if x < 7 else WOOD[2])
g.line([(6.5, 4), (6.5, 9)], GOLD[4])
g.outline(GOLD[0])
g.save("OathCore")
