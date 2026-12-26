"""Redraws the oldest art, finer(edit the pngs by hand after): tiles/<name>.png and icons/<name>.png in assets/art32, which are drawn
over the cells of blocks.png and items.png(see sheetWithOwnArt in assets/assetLoader), the one tile machines and the battery in
machines/, and skins/automaton.png. Running it again overwrites them, name some to draw only those: oldArt.py forge automaton.
Run it from the project folder with a Python that has Pillow."""
import math, random, sys
from PIL import Image

ART = "assets/art32/"
LINE = (24, 20, 30)
WOOD = [(62, 36, 22), (98, 60, 34), (136, 88, 50), (174, 120, 70), (208, 156, 98)]
STONE = [(46, 46, 54), (72, 73, 84), (100, 102, 114), (132, 135, 146), (170, 174, 182)]
STEEL = [(56, 62, 76), (94, 104, 122), (138, 150, 168), (184, 196, 210), (232, 240, 248)]
GOLD = [(112, 68, 22), (176, 118, 34), (228, 176, 62), (255, 226, 132), (255, 248, 206)]
NAVY = [(20, 26, 56), (32, 44, 88), (46, 66, 124), (68, 96, 164), (104, 140, 206)]
CYAN = [(22, 84, 120), (40, 146, 188), (92, 214, 240), (172, 244, 255), (236, 255, 255)]
VIOLET = [(48, 30, 84), (82, 52, 136), (122, 82, 190), (164, 124, 230), (214, 186, 255)]
DUSK = [(30, 26, 44), (46, 40, 64), (64, 57, 86), (86, 78, 112), (116, 108, 146)]
FIRE = [(150, 34, 16), (222, 78, 22), (255, 142, 36), (255, 206, 84), (255, 246, 190)]
LEAF = [(32, 74, 34), (48, 108, 42), (74, 146, 54), (112, 184, 70), (160, 216, 98)]
PAPER = [(150, 118, 78), (200, 170, 118), (232, 208, 158), (248, 234, 198), (255, 250, 230)]
GREY = [(58, 58, 62), (112, 112, 116), (164, 164, 168), (210, 210, 212), (252, 252, 252)]       # Icons, the game tints them


class Pic:
    def __init__(self, w=32, h=32):
        self.im = Image.new("RGBA", (w, h))
        self.px, self.w, self.h = self.im.load(), w, h

    def dot(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[x, y] = tuple(c[:3]) + (255,)

    def dots(self, c, *points):
        for x, y in points:
            self.dot(x, y, c)

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.dot(x, y, c)

    def block(self, x0, y0, x1, y1, pal, base=2):
        """A box lit from the top left: a light edge above and left, a dark one below and right"""
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                i = base
                if y == y1 or x == x1:
                    i -= 1
                if (y == y0 or x == x0) and y != y1 and x != x1:
                    i += 1
                self.dot(x, y, pal[max(0, min(4, i))])

    def fill(self, inside, pal, bias=0.):
        """A round thing: inside(x, y) under 1 is in it, lit from the top left"""
        for y in range(self.h):
            for x in range(self.w):
                d = inside(x, y)
                if d <= 1:
                    gx, gy = inside(x + 1, y) - inside(x - 1, y), inside(x, y + 1) - inside(x, y - 1)
                    n = math.hypot(gx, gy) or 1
                    lit = -(gx * .55 + gy * .8) / n * min(1, d * 1.1)
                    self.dot(x, y, pal[max(0, min(4, int(2.5 + lit * 2 + bias)))])

    def line(self, x0, y0, x1, y1, c, thick=1):
        n = max(abs(x1 - x0), abs(y1 - y0), 1) * 2
        for i in range(int(n) + 1):
            x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
            for a in range(thick):
                for b in range(thick):
                    self.dot(int(x + a - (thick - 1) / 2 + .5), int(y + b - (thick - 1) / 2 + .5), c)

    def has(self, x, y):
        return 0 <= x < self.w and 0 <= y < self.h and self.px[x, y][3] > 0

    def outline(self, c=LINE):
        add = [(x, y) for y in range(self.h) for x in range(self.w) if not self.has(x, y)
               and (self.has(x + 1, y) or self.has(x - 1, y) or self.has(x, y + 1) or self.has(x, y - 1))]
        self.dots(c, *add)
        return self

    def save(self, path):
        self.im.save(ART + path + ".png")


def ellipse(cx, cy, rx, ry):
    return lambda x, y: math.hypot((x - cx) / rx, (y - cy) / ry)


def grain(p, x0, y0, x1, y1, pal, seed):
    """Lines of wood grain along a board"""
    r = random.Random(seed)
    for _ in range(max(1, (x1 - x0) * (y1 - y0) // 26)):
        x, y, n = r.randint(x0, x1), r.randint(y0, y1), r.randint(2, 5)
        for i in range(n):
            if x + i <= x1:
                p.dot(x + i, y, pal[r.choice((1, 1, 3))])


# Blocks
def woodworking():
    p = Pic()
    for x in (3, 25):                       # Legs
        p.block(x, 19, x + 3, 31, WOOD, 1)
    p.block(7, 25, 24, 27, WOOD, 1)
    p.block(8, 22, 14, 24, WOOD, 3)         # Boards waiting on the shelf
    p.block(12, 22, 23, 24, WOOD, 2)
    p.block(0, 14, 31, 18, WOOD, 3)
    grain(p, 1, 15, 30, 17, WOOD, 3)
    p.rect(1, 19, 30, 19, WOOD[0])
    for i in range(14):                     # A saw
        h = 5 - i // 4
        for y in range(h):
            p.dot(4 + i, 13 - y, STEEL[4 if y == h - 1 else 3 if y else (1 if i % 2 else 3)])
    p.block(1, 8, 4, 13, WOOD, 2)
    p.rect(2, 10, 3, 11, LINE)
    p.block(20, 11, 25, 13, WOOD, 4)        # An offcut, a hammer standing on it
    p.block(22, 5, 23, 10, WOOD, 2)
    p.block(19, 3, 26, 6, STEEL, 2)
    p.dots(PAPER[2], (28, 13), (29, 13), (18, 13), (29, 12))        # Shavings
    p.outline().save("tiles/woodworking")


def forge():
    p, r = Pic(), random.Random(4)
    p.block(20, 0, 27, 8, STONE, 1)         # Chimney
    p.block(19, 0, 28, 2, STONE, 3)
    p.rect(3, 6, 28, 31, STONE[0])
    y, row = 7, 0
    while y < 31:                           # Stones
        x = 3 - (row % 2) * 3
        while x < 29:
            w = r.choice((5, 6, 7))
            a, b = max(3, x), min(28, x + w - 1)
            if b > a:
                p.block(a, y, b, min(30, y + 3), STONE, r.choice((1, 2, 2, 3)))
            x += w + 1
        y, row = y + 5, row + 1
    p.block(1, 5, 30, 8, STONE, 3)
    p.block(1, 29, 30, 31, STONE, 2)
    for y in range(12, 29):                 # The mouth
        for x in range(8, 24):
            d = math.hypot((x - 15.5) / 8, min(0, y - 20) / 8)
            if d <= 1:
                p.dot(x, y, STONE[4 if x + y < 30 else 3] if d > .8 and y < 21 or x in (8, 23) else (30, 16, 20))
    for x in range(9, 23):                  # Fire
        h = 5 + 4 * math.sin(x * 1.9) * math.sin(x * .7 + 1) + 5 * (1 - abs(x - 15.5) / 7)
        for i in range(int(h)):
            p.dot(x, 28 - i, FIRE[max(0, min(4, int(4.2 - i / h * 3.6 - abs(x - 15.5) / 5)))])
    p.block(8, 27, 23, 28, STEEL, 0)        # Grate
    p.dots(FIRE[2], (10, 27), (13, 27), (16, 27), (19, 27), (22, 27))
    p.outline().save("tiles/forge")


def chest(name, body, trim, lock, gem=None, studs=True):
    p = Pic()
    for y in range(6, 30):
        lid = y < 16
        inset = {6: 3, 7: 1}.get(y, 0)
        for x in range(2 + inset, 30 - inset):
            shade = (3 if y < 10 else 2 if y < 14 else 1) if lid else (2 if y < 24 else 1)
            if not lid and (y - 17) % 4 == 3 or lid and y == 11:
                shade -= 1
            if x > 25:
                shade -= 1
            p.dot(x, y, body[max(0, shade)])
    grain(p, 4, 8, 26, 14, body, 1)
    grain(p, 4, 18, 26, 27, body, 2)
    for x in (4, 23):                       # Bands
        for y in range(6, 30):
            c = 3 if y < 10 else 2
            p.dots(trim[c], (x + 1, y), (x + 2, y))
            p.dot(x, y, trim[min(4, c + 1)])
            p.dot(x + 3, y, trim[1])
        if studs:
            p.dots(trim[4], (x + 1, 9), (x + 1, 20), (x + 1, 26))
    p.rect(2, 15, 29, 16, trim[1])          # Where it opens
    p.rect(2, 15, 27, 15, trim[3])
    p.rect(2, 17, 29, 17, body[0])
    p.block(2, 28, 29, 29, trim, 1)
    p.block(13, 12, 18, 20, lock, 2)
    if gem:
        p.rect(14, 14, 17, 18, gem[1])
        p.dots(gem[4], (15, 14), (14, 15), (15, 15))
        p.dots(gem[2], (15, 16), (16, 15), (16, 16))
    else:
        p.dots(LINE, (15, 15), (16, 15), (15, 16), (16, 16), (15, 17), (16, 17), (15, 18))
    p.outline().save("tiles/" + name)


def altar():
    p = Pic()
    p.block(3, 29, 28, 31, DUSK, 2)
    p.block(6, 26, 25, 28, DUSK, 3)
    for y in range(13, 26):                 # A waisted pillar
        half = 7 - int(2.2 * math.sin((y - 13) / 12 * math.pi))
        for x in range(16 - half, 16 + half):
            d = (x - 15.5) / half
            p.dot(x, y, DUSK[3 if d < -.55 else 2 if d < .3 else 1 if d < .75 else 0])
    for x, y in ((16, 15), (17, 15), (15, 16), (14, 17), (14, 18), (14, 19), (14, 20), (15, 21), (16, 22), (17, 22), (15, 17), (15, 20)):
        p.dot(x, y, VIOLET[3])              # A crescent cut in it
    p.dots(VIOLET[4], (14, 18), (14, 19))
    for y in range(7, 13):                  # The bowl
        half = 13 - max(0, y - 9) * 2
        for x in range(16 - half, 16 + half):
            d = (x - 15.5) / half
            p.dot(x, y, DUSK[4 if y == 7 else 3 if d < -.4 else 2 if d < .5 else 1])
    p.rect(6, 8, 25, 8, VIOLET[1])
    p.rect(8, 8, 23, 8, VIOLET[3])
    p.rect(11, 7, 20, 7, VIOLET[2])
    p.rect(13, 7, 17, 7, VIOLET[4])
    for x in (3, 27):                       # Horns of the rim
        p.block(x, 4, x + 1, 7, DUSK, 3)
        p.dot(x, 4, VIOLET[4])
    p.outline().save("tiles/altar")


def lairStone():
    """Repeats on every side"""
    p, r = Pic(), random.Random(11)
    p.rect(0, 0, 31, 31, DUSK[0])
    for row, joints in enumerate(((0, 12, 24), (5, 21), (0, 9, 23), (3, 18))):
        y = row * 8
        for i, x in enumerate(joints):
            end = joints[(i + 1) % len(joints)] + (32 if i == len(joints) - 1 else 0)
            tone = r.choice((1, 1, 2))
            for yy in range(y, y + 7):
                for xx in range(x, end - 1):
                    s = tone + (1 if yy == y or xx == x and yy < y + 6 else 0) - (1 if yy == y + 6 or xx == end - 2 else 0)
                    if (xx, yy) in ((x, y), (end - 2, y), (x, y + 6), (end - 2, y + 6)):
                        s = 0
                    p.dot(xx % 32, yy, DUSK[max(0, s)])
            for _ in range(3):              # Chips
                p.dot(r.randint(x + 1, end - 3) % 32, y + r.randint(1, 5), DUSK[r.choice((0, tone + 1))])
    p.dots(VIOLET[1], (14, 2), (15, 2), (16, 3), (17, 4), (18, 4), (11, 19), (12, 19), (13, 20), (13, 21), (26, 27), (27, 27), (28, 28))
    p.dots(VIOLET[2], (15, 3), (12, 20), (27, 28))      # Veins of the crystal
    p.save("tiles/lairStone")


def torch():
    p = Pic()
    for y in range(15, 32):
        p.dots(WOOD[3], (14, y))
        p.dots(WOOD[2], (15, y), (16, y))
        p.dots(WOOD[1], (17, y))
    p.dots(WOOD[1], (15, 22), (15, 23), (16, 27), (16, 28))
    p.block(12, 13, 19, 17, WOOD, 1)        # Wrapped in cloth
    p.line(12, 16, 19, 14, PAPER[0])
    p.line(12, 14, 16, 13, PAPER[1])
    p.outline()
    for y in range(1, 14):                  # The flame, without a line around it
        half = {1: .6, 2: .9, 3: 1.3, 4: 2, 5: 2.6, 6: 3.3, 7: 4, 8: 4.5, 9: 4.7, 10: 4.5, 11: 4, 12: 3.2, 13: 2.2}[y]
        cx = 15.5 + (1.2 if y < 3 else .6 if y < 5 else 0)
        for x in range(8, 24):
            d = abs(x - cx) / half
            if d <= 1:
                p.dot(x, y, FIRE[max(1, min(4, int(4.6 - d * 2.4 - abs(y - 10) / 3.6)))])
    p.dots(FIRE[2], (11, 5), (20, 3))
    p.save("tiles/torch")


def tallGrass():
    p, r = Pic(), random.Random(8)
    for x, h, lean in ((3, 13, -2), (6, 19, -2), (9, 24, 1), (12, 17, -1), (15, 26, 2), (18, 20, -1), (21, 23, 3), (25, 16, 2), (28, 12, 2)):
        for i in range(h):
            t = i / h
            cx, w = x + lean * t * t * 1.6, 2 if t < .55 else 1
            for k in range(w):
                p.dot(int(cx) + k, 31 - i, LEAF[min(4, int(t * 3.4) + (1 if k == 0 else 0))])
    p.dots(LEAF[4], (17, 5), (18, 5), (10, 7), (25, 8))
    p.outline((22, 48, 30)).save("tiles/tallGrass")


# Machines, their dark glass stays where the game fills it(see docs/art)
GLASS = (13, 14, 30)


def scribesDesk():
    p = Pic()
    for x in (3, 25):
        p.block(x, 18, x + 3, 31, WOOD, 1)
    p.block(7, 18, 24, 22, WOOD, 1)         # A drawer
    p.block(11, 19, 20, 21, WOOD, 2)
    p.dots(GOLD[3], (15, 20), (16, 20))
    p.block(7, 26, 24, 27, WOOD, 1)
    p.block(1, 14, 30, 17, WOOD, 3)
    grain(p, 2, 15, 29, 16, WOOD, 5)
    for y in range(9, 14):                  # An open book
        p.rect(5, y, 11, y, PAPER[3 if y < 12 else 2])
        p.rect(13, y, 19, y, PAPER[4 if y < 12 else 3])
        p.dot(12, y, PAPER[1])
    p.rect(4, 13, 20, 13, WOOD[0])
    for y in (10, 11):
        p.rect(6, y, 10 - y % 2, y, PAPER[1])
        p.rect(14, y, 17 + y % 2, y, PAPER[1])
    p.block(23, 10, 27, 13, NAVY, 2)        # Ink, and a feather in it
    p.rect(24, 9, 26, 9, NAVY[3])
    p.line(25, 8, 27, 3, STEEL[3])
    p.dots(STEEL[4], (28, 1), (28, 2), (27, 2), (28, 3), (29, 1), (27, 4), (28, 4), (26, 5), (26, 6), (29, 2))
    p.dots(STEEL[2], (28, 5), (27, 6), (29, 3))
    p.outline().save("machines/scribesDesk")


def manaBattery():
    p = Pic(64, 64)
    p.block(2, 58, 61, 63, DUSK, 2)         # The foot
    p.block(5, 54, 58, 58, DUSK, 3)
    p.block(6, 3, 57, 57, DUSK, 2)          # The case
    p.block(9, 7, 54, 56, STEEL, 1)
    p.block(10, 8, 53, 55, STEEL, 0)
    p.block(3, 1, 60, 6, VIOLET, 2)         # The crown
    p.rect(8, 3, 55, 3, VIOLET[3])
    for x in range(12, 53, 8):
        p.dots(VIOLET[4], (x, 3), (x + 1, 3))
        p.dots(VIOLET[1], (x, 4), (x + 1, 4))
    for x, side in ((4, 0), (55, 1)):       # Pillars with bands of violet
        p.block(x, 6, x + 4, 57, DUSK, 3)
        for y in (13, 29, 45):
            p.block(x - 1, y, x + 5, y + 4, VIOLET, 2)
            p.dots(VIOLET[4], (x + 1, y + 2), (x + 2, y + 1), (x + 2, y + 2))
    p.rect(12, 10, 51, 53, GLASS)
    for i in range(5):                      # Corners of the glass
        for k in range(5 - i):
            for x, y in ((12 + k, 10 + i), (51 - k, 10 + i), (12 + k, 53 - i), (51 - k, 53 - i)):
                if k + i < 2:
                    p.dot(x, y, STEEL[1])
    p.block(24, 56, 39, 61, VIOLET, 1)      # Where the conduits join
    p.rect(29, 58, 34, 59, CYAN[1])
    p.dots(CYAN[3], (30, 58), (31, 58))
    p.outline().save("machines/manaBattery")


def chunkAnchor():
    p = Pic()
    p.block(3, 28, 28, 31, DUSK, 2)
    p.block(6, 25, 25, 28, DUSK, 3)
    for y in range(4, 25):                  # A standing stone
        half = 7 if y > 6 else 4 + (y - 3)
        for x in range(16 - half, 16 + half):
            d = (x - 15.5) / half
            p.dot(x, y, DUSK[3 if d < -.7 else 2 if d < .55 else 1])
    p.block(10, 6, 21, 21, VIOLET, 2)
    p.rect(12, 8, 19, 19, GLASS)
    p.dots(VIOLET[4], (10, 6), (21, 6), (10, 21), (21, 21))
    for x in (5, 24):                       # Chains hold it down
        for y in range(9, 28, 3):
            p.dots(STEEL[3], (x, y), (x + 1, y))
            p.dots(STEEL[1], (x + 2, y + 1), (x, y + 1))
            p.dot(x + 1, y + 2, STEEL[2])
        p.block(x, 7, x + 2, 9, STEEL, 2)
    p.block(13, 0, 18, 3, VIOLET, 3)
    p.dots(VIOLET[4], (15, 0), (16, 0), (15, 1))
    p.outline().save("machines/chunkAnchor")


def manaConduit():
    p = Pic()
    p.block(6, 28, 25, 31, DUSK, 2)
    p.block(9, 25, 22, 28, DUSK, 3)
    for y in range(19, 25):
        p.dots(DUSK[3], (13, y), (14, y))
        p.dots(DUSK[2], (15, y), (16, y))
        p.dots(DUSK[1], (17, y), (18, y))
    p.block(8, 17, 23, 19, VIOLET, 2)
    p.block(11, 20, 20, 21, VIOLET, 1)
    for y in range(4, 17):                  # Claws around the crystal
        bend = 0 if y > 6 else 7 - y
        p.dots(VIOLET[3], (8 + bend // 2, y))
        p.dots(VIOLET[2], (9 + bend // 2, y), (22 - bend // 2, y))
        p.dots(VIOLET[1], (23 - bend // 2, y))
    p.rect(12, 4, 19, 15, GLASS)
    p.dots(VIOLET[1], (12, 4), (19, 4), (12, 15), (19, 15))
    p.dots(VIOLET[4], (9, 17), (15, 18), (16, 18))
    p.outline().save("machines/manaConduit")


# Icons
def bar():
    p = Pic()
    for y in range(9, 25):
        top = y < 15
        a = 10 - (y - 9) if top else 3 + (y - 15) // 4
        b = 26 - (y - 9) // 6 if top else 22 + (y - 15) // 5
        for x in range(max(2, a), b + 1):
            p.dot(x, y, GREY[4 if top and x + y < 24 else 3 if top else 2 if y < 20 else 1])
    for y in range(9, 25):                  # Its end
        for x in range(23, 30):
            if y >= 9 + (26 - x) * .9 - 2 and y <= 27 - (x - 20) * .6 and not (y < 11 and x < 26):
                p.dot(x, y, GREY[1 if x < 27 else 0] if y > 13 - (x - 23) * .8 else GREY[3])
    p.rect(8, 17, 18, 17, GREY[1])          # A stamp
    p.rect(8, 18, 18, 18, GREY[3])
    p.dots(GREY[4], (10, 11), (11, 10), (12, 10), (13, 10))
    p.outline().save("icons/bar")


def gel():
    p = Pic()
    body = ellipse(15.5, 19, 12.5, 10)
    tip = lambda x, y: math.hypot((x - 16) / 5, (y - 10) / 6)
    p.fill(lambda x, y: min(body(x, y), tip(x, y)) if y < 27.5 else 2, GREY, .3)
    p.dots(GREY[4], (10, 14), (11, 13), (12, 12), (9, 15), (9, 16), (10, 15), (14, 8), (14, 9))
    for x, y in ((18, 20), (13, 23), (22, 17)):
        p.dots(GREY[4], (x, y))
        p.dots(GREY[1], (x + 1, y + 1), (x + 1, y), (x, y + 1))
    p.outline().save("icons/gel")


def bone():
    p = Pic()
    for i in range(-3, 4):
        p.line(9 + max(0, i) * .5 + i * .35, 22 + i * .35 - 0, 22 + i * .35, 9 + i * .35, GREY[4 if i < -1 else 3 if i < 1 else 2 if i < 3 else 1], 1)
    ends = [ellipse(6.5, 21.5, 3.6, 3.6), ellipse(10.5, 25.5, 3.6, 3.6), ellipse(21.5, 6.5, 3.6, 3.6), ellipse(25.5, 10.5, 3.6, 3.6)]
    for e in ends:
        p.fill(e, GREY, .8)
    p.dots(GREY[1], (14, 19), (15, 18), (19, 14))
    p.outline().save("icons/bone")


def flesh():
    p, r = Pic(), random.Random(6)
    p.fill(lambda x, y: math.hypot((x - 15) / (12 + 1.6 * math.sin(math.atan2(y - 16, x - 15) * 5)), (y - 17) / (9.4 + math.sin(math.atan2(y - 16, x - 15) * 4 + 1))), GREY)
    p.fill(ellipse(21, 13.5, 5, 4), GREY, 1.1)      # The cut end of a bone in it
    p.fill(ellipse(21, 13.5, 2.4, 1.8), GREY, -1.6)
    for x, y, n in ((6, 18, 6), (9, 21, 9), (8, 14, 5), (17, 23, 6)):
        p.line(x, y, x + n, y + 1, GREY[1])
        p.line(x, y - 1, x + n - 2, y, GREY[3])
    p.dots(GREY[0], (12, 17), (13, 17), (19, 20), (20, 20), (7, 16))
    p.outline().save("icons/flesh")


def ink():
    p = Pic()
    for y in range(12, 29):
        half = min(10, 4 + (y - 12) * 2) if y < 27 else 9
        for x in range(16 - half, 16 + half):
            d = (x - 15.5) / half
            c = 3 if y < 17 else 2 if d < .35 else 1
            if y >= 17 and d < -.6:
                c = 3
            p.dot(x, y, GREY[c])
    p.rect(8, 17, 24, 17, GREY[4])
    p.dots(GREY[4], (8, 19), (8, 20), (8, 21), (9, 19), (9, 20), (9, 23))
    p.block(12, 8, 19, 11, GREY, 3)
    p.block(13, 3, 18, 8, GREY, 1)          # The stopper
    p.fill(ellipse(16, 22.5, 3.2, 3.4), GREY, 1.4)   # A drop on the label
    p.dots(GREY[4], (16, 18), (16, 19), (15, 19))
    p.outline().save("icons/ink")


def hay():
    p, r = Pic(), random.Random(2)
    for y in range(8, 27):
        for x in range(3, 29):
            top = y < 13
            p.dot(x, y, GREY[max(1, min(4, (3 if top else 2) + r.choice((-1, 0, 0, 0, 1))))])
    for _ in range(26):                     # Straws
        x, y, n = r.randint(3, 25), r.randint(9, 25), r.randint(2, 5)
        p.line(x, y, x + n, y + r.choice((-1, 0, 1)), GREY[r.choice((1, 4, 3))])
    p.rect(3, 13, 28, 13, GREY[1])
    for x in (8, 21):                       # Two ropes
        p.block(x, 8, x + 2, 26, GREY, 1)
        p.dots(GREY[3], (x, 10), (x + 1, 12), (x, 15), (x + 1, 17), (x, 20), (x + 1, 22), (x, 25))
    p.dots(GREY[3], (2, 11), (1, 10), (29, 16), (30, 15), (2, 21), (29, 23), (30, 24), (13, 7), (12, 6), (24, 7), (25, 6), (17, 27), (6, 27))
    p.outline().save("icons/hay")


def shard():
    p = Pic()
    def crystal(cx, base, h, half, lean):
        for i in range(h):
            t = i / h
            w = half if t < .62 else half * (1 - t) / .38
            c = cx + lean * i
            for x in range(int(c - w + .5), int(c + w + .5) + 1):
                d = (x - c) / max(w, .6)
                p.dot(x, base - i, GREY[4 if d < -.35 else 2 if d < .3 else 1])
    crystal(8, 26, 14, 2.6, -.22)
    crystal(24, 26, 15, 2.8, .2)
    crystal(16, 28, 26, 4.4, .02)
    p.line(16, 27, 16, 12, GREY[3])
    p.dots(GREY[4], (13, 13), (13, 14), (13, 15), (14, 10))
    p.outline().save("icons/shard")


def dust():
    p, r = Pic(), random.Random(5)
    for x in range(3, 29):
        h = 11 * math.exp(-((x - 15) / 7.5) ** 2) + r.random() * 1.4
        for i in range(int(h)):
            p.dot(x, 28 - i, GREY[max(1, min(4, int(1.6 + i / 11 * 2.2 + (.7 if x < 14 else -.4) + r.choice((-.7, 0, 0, .8)))))])
    p.outline()
    for x, y, big in ((9, 9, 1), (22, 7, 1), (16, 12, 0), (25, 15, 0), (5, 16, 0), (15, 4, 0)):     # Sparkles
        p.dot(x, y, GREY[4])
        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            p.dot(x + a, y + b, GREY[3 if big else 2])
            if big:
                p.dot(x + 2 * a, y + 2 * b, GREY[1])
    p.save("icons/dust")


def wing():
    p = Pic()
    top = lambda x: 6 + ((x - 5) / 23) ** 2 * 6
    tips = (6, 13, 20, 28)
    for x in range(5, 29):
        k = max(i for i in range(3) if x >= tips[i] - 1)
        a, b = tips[k], tips[k + 1]
        t = (x - a) / (b - a)
        low = (27, 25, 21, 13)[k] * (1 - t) + (27, 25, 21, 13)[k + 1] * t - 6 * math.sin(max(0, min(1, t)) * math.pi)
        for y in range(int(top(x)), int(low) + 1):
            p.dot(x, y, GREY[2 if (y - top(x)) < 6 else 1])
    for tx, ty in ((6, 27), (13, 25), (20, 21), (28, 13)):      # Fingers
        p.line(6, 7, tx, ty, GREY[4])
    p.line(5, 6, 28, 12, GREY[3], 2)
    p.block(4, 4, 7, 8, GREY, 3)
    p.dots(GREY[4], (3, 3), (4, 3))
    p.outline().save("icons/wing")


def scroll():
    p = Pic()
    p.rect(7, 7, 24, 24, GREY[4])
    p.rect(23, 7, 24, 24, GREY[3])
    for y, n in ((11, 13), (14, 10), (17, 12), (20, 7)):
        p.rect(9, y, 9 + n - 1, y, GREY[1])
    for y in (3, 24):                       # Rolled at both ends
        p.block(5, y, 26, y + 4, GREY, 3)
        p.rect(6, y + 1, 25, y + 1, GREY[4])
        for x in (2, 27):
            p.block(x, y + 1, x + 2, y + 3, GREY, 1)
    p.rect(7, 8, 24, 8, GREY[2])
    p.fill(ellipse(20, 20.5, 2.8, 2.8), GREY, -1)   # A seal
    p.outline().save("icons/scroll")


def helmet():
    p = Pic()
    p.fill(lambda x, y: math.hypot((x - 15.5) / 12, (y - 17) / 13) if y <= 19 else (0 if 4 <= x <= 27 and y <= 26 and abs(x - 15.5) > 3.4 else 2), GREY, .2)
    for y in range(20, 27):
        for x in range(4, 28):
            if p.has(x, y):
                p.dot(x, y, GREY[3 if x < 7 else 2 if x < 20 else 1])
    p.rect(4, 17, 27, 18, GREY[3])          # The brow
    p.rect(4, 19, 27, 19, GREY[1])
    p.rect(15, 5, 16, 24, GREY[3])          # The ridge down to the nose
    p.rect(17, 6, 17, 24, GREY[1])
    for x in (7, 11, 20, 24):
        p.dot(x, 17, GREY[4])
    p.dots(GREY[4], (8, 9), (9, 8), (10, 7), (7, 10), (7, 11), (8, 10))
    p.rect(7, 21, 12, 22, LINE)
    p.rect(19, 21, 24, 22, LINE)
    p.outline().save("icons/helmet")


def chestplate():
    p = Pic()
    for y in range(4, 29):
        half = 8 if y < 6 else 9 if y < 19 else 9 - (y - 19) // 3 if y < 24 else 8
        for x in range(16 - half, 16 + half):
            if y < 8 and abs(x - 15.5) < 4 - (y - 4):
                continue
            d = (x - 15.5) / half
            p.dot(x, y, GREY[3 if d < -.5 else 2 if d < .4 else 1])
    for x0, x1 in ((2, 8), (23, 29)):       # Shoulders
        p.fill(ellipse((x0 + x1) / 2, 8.5, 4.2, 4.6), GREY, .3)
        p.rect(x0, 11, x1, 11, GREY[1])
    p.rect(15, 9, 15, 20, GREY[3])
    p.rect(16, 9, 16, 20, GREY[1])
    for x in range(8, 24):                  # Under the breast, and a belt
        p.dot(x, 17 + (1 if abs(x - 15.5) < 4 else 0), GREY[1])
    p.block(8, 22, 23, 24, GREY, 1)
    p.block(13, 21, 18, 25, GREY, 3)
    p.dots(GREY[4], (9, 10), (9, 11), (10, 9), (10, 10), (4, 6), (5, 6))
    p.outline().save("icons/chestplate")


def leggings():
    p = Pic()
    for y in range(4, 29):
        for x in range(6, 26):
            gap = 0 if y < 10 else 1.5 + (y - 10) * .08
            if abs(x - 15.5) < gap:
                continue
            leg = x < 16
            d = (x - (6 if leg else 17)) / 9
            p.dot(x, y, GREY[3 if d < .25 else 2 if d < .7 else 1])
    p.block(6, 3, 25, 6, GREY, 1)
    p.block(13, 2, 18, 7, GREY, 3)
    for x in (6, 17):                       # Knees
        p.fill(ellipse(x + 4, 16.5, 4.4, 3.2), GREY, .7)
        p.rect(x, 20, x + 8, 20, GREY[1])
        p.rect(x, 25, x + 8, 25, GREY[1])
    p.outline().save("icons/leggings")


def boots():
    p = Pic()
    for ox, lit in ((1, 0), (16, 0)):
        for y in range(5, 28):
            a, b = 2, 8 if y < 20 else 8 + min(5, (y - 19) * 2)
            for x in range(a, b + 1):
                p.dot(ox + x, y, GREY[3 if x < 4 else 2 if x < 7 or y > 21 else 1])
        p.block(ox + 1, 4, ox + 9, 8, GREY, 3)
        p.rect(ox + 2, 14, ox + 8, 14, GREY[1])
        p.rect(ox + 2, 15, ox + 8, 15, GREY[4])
        p.rect(ox + 2, 19, ox + 8, 19, GREY[1])
        p.rect(ox + 2, 27, ox + 13, 28, GREY[0])
        p.dots(GREY[4], (ox + 9, 22), (ox + 10, 22), (ox + 3, 10), (ox + 3, 11))
    p.outline().save("icons/boots")


def trinket():
    p = Pic()
    for i in range(24):                     # A fine chain
        t = i / 23 * math.pi
        x, y = 15.5 - 10 * math.cos(t), 12 - 10 * math.sin(t) * (1 if True else 0)
        p.dot(int(x + .5), int(y + .5), GREY[4 if i % 2 else 1])
    p.line(5, 12, 13, 17, GREY[3])
    p.line(26, 12, 18, 17, GREY[2])
    p.block(14, 14, 17, 17, GREY, 3)
    p.fill(ellipse(15.5, 23, 7, 6.6), GREY, -.5)
    p.fill(ellipse(15.5, 23, 4.6, 4.3), GREY, 1.2)
    p.dots(GREY[4], (13, 21), (14, 20), (14, 21))
    p.outline().save("icons/trinket")


def core():
    """The hearts that call bosses, a wand's own cores are sprites of the tools sheet"""
    p, r = Pic(), random.Random(9)
    def heart(x, y):
        a, b = (x - 15.5) / 12.5, (15 - y) / 12.5
        v = (a * a + b * b - .62) ** 3 - a * a * b ** 3 * 1.4
        return 1 + v * 8 if v > 0 else max(.05, 1 + v * 4.2)
    p.fill(heart, GREY, -.3)
    p.line(15, 8, 13, 13, GREY[0]); p.line(13, 13, 17, 17, GREY[0]); p.line(17, 17, 14, 22, GREY[0]); p.line(17, 17, 22, 15, GREY[0]); p.line(13, 13, 8, 14, GREY[0])
    p.line(16, 8, 14, 13, GREY[4]); p.line(14, 13, 18, 17, GREY[4]); p.line(18, 17, 15, 22, GREY[4])
    p.dots(GREY[4], (8, 8), (9, 7), (8, 9), (20, 8), (21, 8))
    p.outline().save("icons/core")


# The automaton: a figure of carved stone its Automaton Core holds together, light in its joints, a rune in its chest
ROCK = [(40, 46, 62), (62, 72, 92), (88, 102, 124), (118, 136, 158), (158, 178, 196)]


def automaton():
    mask = Image.open(ART + "skins/humanoid_template.png").convert("RGBA").load()
    p, r = Pic(92, 48), random.Random(3)
    cells = {"head": (0, 0, 32, 32), "torso": (32, 0, 32, 44), "upper": (64, 0, 12, 24), "fore": (64, 24, 12, 24), "leg": (76, 0, 16, 48)}
    for name, (cx, cy, w, h) in cells.items():
        inside = lambda x, y: cx <= x < cx + w and cy <= y < cy + h and mask[x, y][3] > 0
        for y in range(cy, cy + h):
            row = [x for x in range(cx, cx + w) if inside(x, y)]
            if not row:
                continue
            a, b = row[0], row[-1]
            for x in row:
                d = (x - (a + b) / 2) / max(1, (b - a) / 2)
                s = 3 if d < -.5 else 2 if d < .35 else 1
                if (x * 7 + y * 13 + (x * y) % 5) % 23 == 0:        # Pits of the stone
                    s -= 1
                open_side = name in ("upper", "fore") and y in (cy, cy + h - 1) or name == "torso" and y == cy
                edge = not (inside(x - 1, y) and inside(x + 1, y) and (inside(x, y - 1) or open_side) and (inside(x, y + 1) or open_side))
                p.dot(x, y, (26, 30, 44) if edge else ROCK[s])
    def crack(points):
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            p.line(x0, y0, x1, y1, ROCK[0])
    # Head: a smooth mask with a lit slit for the eyes
    for y in range(9, 24):
        for x in range(15, 30):
            if p.has(x, y) and p.px[x, y][:3] != (26, 30, 44):
                p.dot(x, y, ROCK[4 if x < 18 or y < 11 else 3])
    p.rect(14, 8, 28, 8, ROCK[0])
    p.rect(14, 8, 14, 24, ROCK[0])
    p.rect(20, 13, 27, 16, (20, 34, 56))
    p.rect(22, 14, 26, 15, CYAN[3])
    p.dots(CYAN[4], (24, 14), (25, 14))
    p.line(19, 20, 27, 20, ROCK[1])
    p.dots(CYAN[2], (6, 12), (7, 11), (8, 10), (6, 13), (7, 16), (8, 17), (9, 12), (9, 15))       # A mark on its temple
    # Torso: two plates with light between them, the rune of the stone
    for x in range(34, 62):
        if p.has(x, 29) and p.px[x, 29][:3] != (26, 30, 44):
            p.dot(x, 28, ROCK[0]); p.dot(x, 29, CYAN[2]); p.dot(x, 30, CYAN[1]); p.dot(x, 31, ROCK[0])
    for i in range(40):
        t = i / 40 * 2 * math.pi
        p.dot(int(49.5 + 6 * math.cos(t)), int(15.5 + 6 * math.sin(t)), CYAN[2])
    p.rect(49, 11, 50, 20, CYAN[3])
    p.dots(CYAN[2], (48, 13), (51, 13), (48, 18), (51, 18))
    crack([(37, 8), (40, 11), (39, 15)])
    crack([(57, 22), (55, 25), (57, 27)])
    crack([(41, 34), (43, 37), (42, 41)])
    # Light at the elbow, the knee and the ankle
    def band(x0, x1, y):
        for x in range(x0, x1 + 1):
            if p.has(x, y) and p.px[x, y][:3] != (26, 30, 44):
                p.dot(x, y, CYAN[2]); p.dot(x, y + 1, CYAN[1])
    band(64, 75, 20)
    band(64, 75, 40)
    band(76, 91, 22)
    for x in range(76, 92):                 # A heavier foot
        for y in range(38, 47):
            if p.has(x, y) and p.px[x, y][:3] != (26, 30, 44):
                p.dot(x, y, ROCK[3 if y == 38 else 1 if y > 43 else 2])
    p.im.save(ART + "skins/automaton.png")


ALL = [woodworking, forge, altar, lairStone, torch, tallGrass, scribesDesk, manaBattery, chunkAnchor, manaConduit, bar, gel, bone, flesh, ink,
    hay, shard, dust, wing, scroll, helmet, chestplate, leggings, boots, trinket, core, automaton]
CHESTS = {"woodenChest": (WOOD, GOLD, GOLD), "ironChest": (STONE, STEEL, GOLD), "arcaniteChest": (NAVY, CYAN, CYAN, CYAN)}
wanted = sys.argv[1:]
for draw in ALL:
    if not wanted or draw.__name__ in wanted:
        draw()
for name, looks in CHESTS.items():
    if not wanted or name in wanted:
        chest(name, *looks)
