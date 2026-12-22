# The bosses' wand parts(items/wandParts): a core, a mote, a wand rod and a staff rod per boss, each a file of its own in
# assets/art32/tools/ that the game draws over the tools sheet(see ToolLook ownSprites), so they can be edited one by one
# Rods point right with the core sockets of animations/toolSprites: a wand's at 52, 11, a staff's at 104, 15 and 120, 15
# The game cuts the hole a core shows through(ToolLook carve), so a rod only needs something solid around it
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


def arc(cx, cy, r, a0, a1, r0, r1, n=14):
    # Stroke points along a circle, degrees with 0 toward the head and up positive, thinning from r0 to r1
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy - r * math.sin(math.radians(a0 + (a1 - a0) * i / n)),
             r0 + (r1 - r0) * i / n) for i in range(n + 1)]


def flip(points, cy):
    return [(p[0], 2 * cy - p[1]) + tuple(p[2:]) for p in points]


# Rods: g the grid, cy its middle row, x1 where the stick ends, cores the sockets, top how far the staff's cage reaches
def obsidian(g, cy, x1, cores, large):
    n = 9 if large else 5
    # A chipped blade of glass: every length of it a little off the last
    pts = [(1, cy, 1.5)]
    for i in range(1, n + 1):
        pts.append((1 + (x1 - 1) * i / n, cy + (.8 if i % 2 else -.8), 3.6 if i % 2 else 2.8))
    g.stroke(pts, OBSIDIAN, True)
    for cx in cores:
        g.stroke([(cx - 1, cy, 7.6), (cx + 1, cy, 7.6)], OBSIDIAN, True)
    if large:
        claw = [(88, cy - 3, 2.6), (96, cy - 11, 2.4), (112, cy - 12, 1.8), (126, cy - 9, .8)]
    else:
        claw = [(42, cy - 3, 2.6), (47, cy - 8, 2.2), (55, cy - 8.4, 1.8), (62, cy - 5, .8)]
    g.stroke(claw, OBSIDIAN, True)
    g.stroke(flip(claw, cy), OBSIDIAN, True)
    # Lava still glowing in the cracks
    step = 14 if large else 11
    for x in range(6, int(cores[0]) - 16, step):
        g.line([(x, cy - 2), (x + 3, cy), (x + 5, cy - 1), (x + 8, cy + 1)], LAVA[2])
        g.put(x + 3, cy, LAVA[4])
    g.outline(OBSIDIAN[0])


def fulgurite(g, cy, x1, cores, large):
    # The shape of the bolt that made it, sand glass with a spark running inside
    n = 12 if large else 6
    path = [(1 + (x1 - 1) * i / n, cy + (0 if i in (0, n) else (1.9 if i % 2 else -1.9))) for i in range(n + 1)]
    for i in range(2, n - 1, 2):        # Short side branches
        x, y = path[i]
        up = -1 if i % 4 == 0 else 1
        g.stroke([(x, y, 1.6), (x + 5, y + up * 5, .8)], GLASS)
    g.stroke([(x, y, 2.3) for x, y in path], GLASS)
    for cx in cores:
        g.stroke([(cx - .5, cy, 7.4), (cx + .5, cy, 7.4)], GLASS)
    if large:
        fork = [(86, cy, 2), (93, cy - 9, 1.9), (100, cy - 7.5, 1.7), (107, cy - 12.5, 1.6), (114, cy - 10, 1.4), (126, cy - 13, .8)]
    else:
        fork = [(40, cy, 2), (45, cy - 7, 1.8), (50, cy - 6.5, 1.6), (55, cy - 9.2, 1.4), (62, cy - 7, .8)]
    g.stroke(fork, GLASS)
    g.stroke(flip(fork, cy), GLASS)
    g.line([p for p in path if p[0] < cores[0] - 7], SPARK[2])
    for x, y in path[1:-2:2]:
        g.put(x, y, SPARK[4])
    g.outline(GLASS[0])


def feather(g, cy, x1, cores, large):
    # A long feather: a bare quill at the grip, barbs leaning back along it, two small feathers around the core
    start, reach = (22, 9) if large else (14, 7)
    end = cores[0] - 7
    for x in range(start, int(end)):
        k = (x - start) / (end - start)
        tall = reach * math.sin(math.pi * min(1, .12 + k * .8)) * (1 if (x // 3) % 4 else .72)
        for d in range(int(tall) + 1):
            for up in (-1, 1):
                c = FEATHER[3] if (x + d) % 3 == 0 else FEATHER[2] if up < 0 else FEATHER[1]
                if d >= tall - 1.6:
                    c = FEATHER[4] if up < 0 else FEATHER[3]
                g.put(x - d * .7, cy + up * d - (.5 if up < 0 else 0), c)
    g.stroke([(1, cy, 1.2), (x1, cy, 1.9)], [ICE[0], ICE[2], ICE[3], ICE[4], ICE[4]])
    for cx in cores:
        g.stroke([(cx - .5, cy, 7.4), (cx + .5, cy, 7.4)], FEATHER)
    if large:
        wing = [(86, cy, 1.6), (94, cy - 8, 2.6), (108, cy - 11.4, 2.4), (126, cy - 10, .8)]
    else:
        wing = [(40, cy, 1.6), (45, cy - 6.6, 2.2), (53, cy - 8.2, 1.9), (62, cy - 6, .8)]
    g.stroke(wing, FEATHER)
    g.stroke(flip(wing, cy), FEATHER)
    g.outline(FEATHER[0])


def toadbone(g, cy, x1, cores, large):
    # Long bones end to end, knobs where they meet, the jaw of a toad around the core and venom run down the grooves
    joints = [1, 30, 60, 88] if large else [1, 21, 40]
    g.stroke([(1, cy, 2), (x1, cy, 2.2)], BONE)
    for a, b in zip(joints, joints[1:]):
        g.stroke([(a, cy, 3.2), (a + 5, cy, 1.9), (b - 5, cy, 1.9), (b, cy, 3.2)], BONE)
        g.line([(a + 7, cy), (b - 7, cy)], VENOM[2])
        g.put((a + b) / 2, cy, VENOM[4])
    for x in joints[1:]:
        for up in (-1, 1):
            g.stroke([(x - 1.5, cy + up * 2.4, 2), (x + 1.5, cy + up * 2.4, 2)], BONE)
    for cx in cores:
        g.stroke([(cx - .5, cy, 7.4), (cx + .5, cy, 7.4)], BONE)
    if large:
        jaw = [(88, cy - 3, 2.4), (96, cy - 10.5, 2.4), (111, cy - 12, 2), (126, cy - 9, 1)]
        teeth = (98, 104, 110, 116)
    else:
        jaw = [(41, cy - 3, 2.2), (46, cy - 7.8, 2.1), (55, cy - 8.6, 1.7), (62, cy - 5.6, .9)]
        teeth = ()
    g.stroke(jaw, BONE)
    g.stroke(flip(jaw, cy), BONE)
    for x in teeth:
        g.line([(x, cy - 9), (x + 1, cy - 8)], BONE[4])
        g.line([(x, cy + 8), (x + 1, cy + 7)], BONE[4])
    g.outline(BONE[0])


def lancewood(g, cy, x1, cores, large):
    # A painted lance shaft: red wood with a gold band wound around it, a leather grip and a steel guard at the head
    g.stroke([(1, cy, 2.8), (x1, cy, 2.4)], WOOD)
    for x in range(20 if large else 14, int(cores[0]) - 12, 7):
        g.line([(x, cy + 2), (x + 4, cy - 3)], GOLD[3])
        g.line([(x + 1, cy + 2), (x + 5, cy - 3)], GOLD[1])
    for x in range(3, 18 if large else 12, 3):
        g.line([(x, cy - 2), (x, cy + 2)], WOOD[0])
    for cx in cores:
        g.stroke([(cx - .5, cy, 7.4), (cx + .5, cy, 7.4)], STEEL)
    if large:
        guard = [(86, cy - 1, 2.6), (92, cy - 9, 2.4), (108, cy - 11.6, 2), (126, cy - 8, .8)]
    else:
        guard = [(39, cy - 1, 2.4), (44, cy - 7.4, 2.1), (54, cy - 8.4, 1.8), (62, cy - 5, .8)]
    g.stroke(guard, STEEL)
    g.stroke(flip(guard, cy), STEEL)
    g.outline(STEEL[0])


for name, look in (("LancewoodRod", lancewood), ("ObsidianRod", obsidian), ("FulguriteRod", fulgurite), ("PhoenixFeatherRod", feather), ("ToadboneRod", toadbone)):
    g = Grid(64, 22)
    look(g, 11, 50, [52], False)
    g.save(name)
    g = Grid(128, 30)
    look(g, 15, 126, [104, 120], True)
    g.save("Large" + name)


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
