"""Draws the pieces of the early structures(placeholder art, edit the pngs by hand after): the camp, the slime pit, the
mage tower and the unicorn lair, as assets/art32/tiles/*.png. Running it again overwrites them. Run it from the project
folder with a Python that has Pillow."""
import random
from PIL import Image, ImageDraw

ART = "assets/art32/tiles/"
WOOD = [(44, 28, 20), (88, 56, 34), (122, 80, 46), (156, 106, 62), (190, 138, 84)]
STRAW = [(74, 54, 22), (138, 104, 44), (178, 140, 62), (210, 174, 88), (236, 208, 128)]
SLIME = [(16, 52, 24), (44, 112, 44), (78, 164, 62), (128, 214, 92), (212, 250, 170)]
SLATE = [(26, 20, 44), (58, 46, 92), (80, 64, 122), (104, 86, 152), (140, 122, 190)]
STEEL = [(20, 22, 30), (74, 80, 96), (116, 124, 144), (168, 176, 194), (232, 236, 246)]
GOLD = [(74, 46, 8), (160, 106, 24), (216, 154, 44), (244, 200, 84), (255, 240, 176)]
VIOLET = [(34, 16, 62), (82, 44, 140), (124, 76, 196), (176, 130, 240), (232, 212, 255)]
BONE = [(60, 52, 44), (150, 140, 120), (196, 186, 162), (228, 220, 200), (246, 242, 230)]
LAIR = [(24, 22, 38), (50, 48, 72), (70, 68, 98), (94, 92, 128), (130, 128, 168)]
rnd = random.Random(11)


def new():
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def outline(im, color):
    src, px = im.copy().load(), im.load()
    for y in range(32):
        for x in range(32):
            if src[x, y][3] == 0 and any(0 <= a < 32 and 0 <= b < 32 and src[a, b][3] for a, b in ((x-1, y), (x+1, y), (x, y-1), (x, y+1))):
                px[x, y] = color + (255,)


def save(im, name, dark=None):
    if dark:
        outline(im, dark)
    im.save(ART + name + ".png")


def beam(d, x0, x1, y0, y1, pal, up=True):
    # A round bar of wood or stone, lit from the left(or from above when it lies)
    n = (x1 - x0) if up else (y1 - y0)
    for i in range(n + 1):
        t = i / n
        c = pal[1] if t < .12 or t > .86 else pal[4] if t < .3 else pal[3] if t < .55 else pal[2]
        d.line((x0 + i, y0, x0 + i, y1) if up else (x0, y0 + i, x1, y0 + i), fill=c)


# ---- The camp
im, d = new()
beam(d, 12, 19, 0, 31, WOOD)
for y in (5, 13, 22, 29):
    d.line((14, y, 14 + rnd.randint(1, 3), y + 2), fill=WOOD[1])
d.rectangle((11, 0, 20, 1), fill=WOOD[1])
save(im, "campPost", WOOD[0])

im, d = new()               # Thatch: rows of straw, torn at the bottom
for row in range(4):
    for x in range(32):
        top, tall = row * 7, 8 + ((x * 7 + row * 5) % 4)
        for y in range(top, min(32, top + tall)):
            k = (y - top) / tall
            c = STRAW[4 if k < .15 else 3 if k < .4 else 2 if k < .75 else 1]
            if (x * 5 + row * 3) % 7 == 0:
                c = STRAW[1]
            im.putpixel((x, y), c + (255,))
for x in range(32):
    for y in range(28 + (x * 5) % 4, 32):
        im.putpixel((x, y), STRAW[0] + (255,))
save(im, "campThatch")

im, d = new()               # A bedroll, the pillow at the left
d.rectangle((1, 27, 30, 31), fill=(112, 44, 40))
d.rectangle((8, 25, 30, 28), fill=(156, 66, 54))
d.line((8, 25, 30, 25), fill=(192, 96, 74))
for x in (14, 22):
    d.line((x, 25, x, 31), fill=(210, 176, 120))
d.rectangle((1, 23, 8, 28), fill=BONE[3])
d.line((1, 23, 8, 23), fill=BONE[4])
save(im, "campBedroll", (44, 18, 18))

im, d = new()               # A barrel and a small crate in front of it
d.rectangle((14, 8, 29, 31), fill=WOOD[2])
for x, c in ((14, 1), (15, 3), (18, 4), (21, 3), (25, 2), (28, 1), (29, 1)):
    d.line((x, 8, x, 31), fill=WOOD[c])
for y in (11, 20, 28):
    d.rectangle((13, y, 30, y + 1), fill=STEEL[1])
    d.point((17, y), fill=STEEL[3])
d.rectangle((2, 18, 17, 31), fill=WOOD[3])
d.rectangle((2, 18, 17, 31), outline=WOOD[1])
d.line((3, 19, 16, 30), fill=WOOD[1])
d.line((4, 19, 17, 30), fill=WOOD[4])
d.line((3, 19, 16, 19), fill=WOOD[4])
save(im, "campCrates", WOOD[0])

im, d = new()               # Bones and a skull
d.line((3, 30, 16, 28), fill=BONE[3], width=2)
d.line((6, 27, 14, 31), fill=BONE[2], width=2)
for p in ((2, 29), (16, 27), (5, 26), (14, 30)):
    d.rectangle((p[0], p[1], p[0] + 1, p[1] + 1), fill=BONE[4])
d.ellipse((18, 20, 28, 29), fill=BONE[3])
d.rectangle((20, 28, 26, 31), fill=BONE[2])
d.rectangle((20, 24, 21, 26), fill=BONE[0])
d.rectangle((24, 24, 25, 26), fill=BONE[0])
for x in (21, 23, 25):
    d.point((x, 30), fill=BONE[0])
save(im, "campBones", BONE[0])

# ---- The slime pit
im, d = new()               # Slime hanging from the ceiling
for x0, x1, tall in ((0, 7, 9), (6, 13, 21), (12, 20, 12), (19, 25, 27), (24, 31, 10)):
    for x in range(x0, x1 + 1):
        k = abs((x + .5 - (x0 + x1 + 1) / 2) / ((x1 - x0 + 1) / 2))
        for y in range(0, int(tall * (1 - k * k * k)) + 1):
            im.putpixel((x, y), SLIME[1 if y > tall * (1 - k * k * k) - 2 else 3 if k < .3 and x < (x0 + x1) / 2 else 2] + (235,))
d.rectangle((9, 12, 10, 14), fill=SLIME[4])
d.rectangle((21, 18, 22, 21), fill=SLIME[4])
save(im, "slimeDrip", SLIME[0])

im, d = new()               # A puddle with bubbles
d.ellipse((0, 26, 31, 35), fill=SLIME[2] + (235,))
d.ellipse((4, 27, 24, 31), fill=SLIME[3] + (235,))
d.line((8, 27, 15, 27), fill=SLIME[4])
for x, y, r in ((20, 23, 3), (9, 24, 2), (26, 26, 2)):
    d.ellipse((x - r, y - r, x + r, y + r), fill=SLIME[2])
    d.point((x - 1, y - 1), fill=SLIME[4])
save(im, "slimePuddle", SLIME[0])

im, d = new()               # Mushrooms that glow in the slime
for x, y, r in ((9, 17, 8), (22, 22, 6), (16, 26, 4)):
    d.rectangle((x - 1, y, x + 1, 31), fill=BONE[2])
    d.line((x - 1, y, x - 1, 31), fill=BONE[4])
    d.pieslice((x - r, y - r, x + r, y + r), 180, 360, fill=SLIME[2])
    d.line((x - r, y, x + r, y), fill=SLIME[1])
    d.arc((x - r, y - r, x + r, y + r), 200, 290, fill=SLIME[3])
    d.rectangle((x - r // 2, y - r // 2 - 1, x - r // 2 + 1, y - r // 2), fill=SLIME[4])
    d.point((x + r // 3, y - r // 2), fill=SLIME[4])
save(im, "slimeShroom", SLIME[0])

im, d = new()               # The beam over a mine's posts
beam(d, 0, 31, 21, 30, WOOD, up=False)
for x in (4, 27):
    d.rectangle((x, 24, x + 1, 26), fill=STEEL[2])
d.line((10, 26, 19, 27), fill=WOOD[1])
save(im, "mineLintel", WOOD[0])

im, d = new()               # A pickaxe left leaning on a heap of rubble
for x, y, r in ((7, 28, 5), (16, 27, 6), (25, 29, 5)):
    d.ellipse((x - r, y - r, x + r, y + r), fill=(96, 94, 100))
    d.arc((x - r, y - r, x + r, y + r), 190, 290, fill=(150, 148, 156))
d.rectangle((18, 24, 19, 25), fill=(226, 138, 76))
d.rectangle((8, 27, 9, 28), fill=(226, 138, 76))
d.line((9, 29, 23, 8), fill=WOOD[3], width=2)
d.arc((10, 3, 32, 25), 200, 330, fill=STEEL[3], width=3)
save(im, "minePick", (24, 22, 28))

# ---- The mage tower
def slates(inside):
    im, d = new()
    for y in range(32):
        for x in range(32):
            if inside(x, y):
                row = y // 8
                bx, by = (x + 5 * (row % 2)) % 10, y % 8
                low = 7 - (1 if bx in (1, 8) else 2 if bx in (0, 9) else 0)
                c = 0 if by > low or bx == 9 else 4 if by == 0 else 3 if bx < 3 else 2 if by < 5 else 1
                im.putpixel((x, y), SLATE[c] + (255,))
    return im, d

im, d = slates(lambda x, y: True)
save(im, "towerRoof")
im, d = slates(lambda x, y: x + y >= 31)
for k in range(32):
    for t in range(3):
        if 31 - k + t < 32:
            im.putpixel((31 - k + t, k), (GOLD[3] if t == 0 else GOLD[2] if t == 1 else GOLD[0]) + (255,))
save(im, "towerRoofLeft")
im.transpose(Image.FLIP_LEFT_RIGHT).save(ART + "towerRoofRight.png")
im, d = slates(lambda x, y: abs(x - 15.5) <= y / 2 + .5)
for y in range(32):
    for s in (-1, 1):
        x = int(15.5 + s * (y / 2))
        im.putpixel((x, y), GOLD[3 if s < 0 else 2] + (255,))
save(im, "towerRoofTip")

im, d = new()               # A crystal on a spike
d.rectangle((15, 20, 16, 31), fill=GOLD[2])
d.rectangle((12, 26, 19, 28), fill=GOLD[3])
d.polygon([(16, 2), (22, 11), (16, 22), (9, 11)], fill=VIOLET[2])
d.polygon([(16, 2), (9, 11), (16, 22)], fill=VIOLET[3])
d.polygon([(15, 5), (12, 11), (15, 14)], fill=VIOLET[4])
save(im, "towerFinial", VIOLET[0])

im, d = new()               # An arched window with the day behind it
d.rectangle((7, 12, 24, 30), fill=STEEL[1])
d.pieslice((7, 2, 24, 22), 180, 360, fill=STEEL[1])
d.rectangle((9, 12, 22, 28), fill=(126, 164, 214))
d.pieslice((9, 4, 22, 20), 180, 360, fill=(150, 188, 232))
d.polygon([(9, 24), (22, 11), (22, 16), (9, 29)], fill=(186, 214, 244))
d.line((15, 4, 15, 28), fill=STEEL[1], width=2)
d.line((9, 16, 22, 16), fill=STEEL[1], width=2)
d.rectangle((5, 29, 26, 31), fill=STEEL[2])
d.line((5, 29, 26, 29), fill=STEEL[3])
save(im, "towerWindow", STEEL[0])

im, d = new()               # Shelves of books, one stands on another
d.rectangle((0, 0, 31, 31), fill=WOOD[1])
for y in (0, 11, 22):
    d.rectangle((2, y + 2, 29, y + 10 if y < 22 else 31), fill=(34, 22, 20))
    x = 3
    while x < 27:
        w, tall = rnd.choice((2, 3, 3, 4)), rnd.randint(5, 8)
        c = rnd.choice(((150, 52, 46), (58, 92, 148), (72, 128, 74), (120, 72, 160), (196, 148, 62), (96, 90, 104)))
        if rnd.random() < .86:
            d.rectangle((x, y + 10 - tall, x + w - 1, y + 9), fill=c)
            d.line((x, y + 10 - tall, x, y + 9), fill=tuple(min(255, k + 46) for k in c))
        x += w
    d.line((1, y + 10, 30, y + 10), fill=WOOD[3])
d.line((0, 0, 0, 31), fill=WOOD[3])
d.line((31, 0, 31, 31), fill=WOOD[0])
save(im, "towerShelf")

im, d = new()               # A desk with potions and an open book
d.rectangle((1, 19, 30, 22), fill=WOOD[3])
d.line((1, 19, 30, 19), fill=WOOD[4])
for x in (3, 26):
    d.rectangle((x, 23, x + 2, 31), fill=WOOD[2])
d.line((5, 27, 26, 27), fill=WOOD[1])
for x, c in ((5, (92, 196, 120)), (11, (206, 92, 190))):
    d.rectangle((x + 1, 9, x + 2, 12), fill=(190, 210, 220))
    d.ellipse((x - 1, 11, x + 4, 18), fill=c)
    d.point((x, 13), fill=(255, 255, 255))
    d.rectangle((x + 1, 8, x + 2, 8), fill=WOOD[2])
d.polygon([(17, 17), (22, 15), (22, 18), (17, 18)], fill=BONE[4])
d.polygon([(22, 15), (28, 17), (28, 18), (22, 18)], fill=BONE[2])
save(im, "towerDesk", WOOD[0])

def banner(cloth, edge, symbol):
    im, d = new()
    d.rectangle((5, 1, 26, 3), fill=GOLD[2])
    d.polygon([(8, 4), (23, 4), (23, 29), (15, 24), (8, 29)], fill=cloth[1])
    d.line((9, 4, 9, 27), fill=cloth[2])
    d.line((22, 4, 22, 27), fill=cloth[0])
    symbol(d)
    save(im, edge[0], edge[1])

def ring(d):
    d.ellipse((11, 8, 20, 17), outline=GOLD[3])
    d.polygon([(15, 9), (18, 15), (12, 15)], outline=GOLD[4])
banner(((58, 28, 104), (88, 46, 148), (122, 74, 190)), ("towerBanner", VIOLET[0]), ring)

# ---- The unicorn lair
im, d = new()               # A pillar carved out of the wall: its shaft, the top and the foot
beam(d, 8, 23, 0, 31, LAIR)
for x in (12, 16, 20):
    d.line((x, 0, x, 31), fill=LAIR[1])
save(im, "lairPillar")
def cap(name, flip):
    im, d = new()
    beam(d, 8, 23, 8, 31, LAIR)
    for x in (12, 16, 20):
        d.line((x, 10, x, 31), fill=LAIR[1])
    for y, w, c in ((0, 15, 4), (1, 15, 3), (4, 13, 2), (6, 11, 3), (8, 10, 1)):
        d.rectangle((16 - w, y, 15 + w, y + 2), fill=LAIR[c])
    for x in (6, 15, 24):
        d.rectangle((x, 2, x + 1, 3), fill=VIOLET[3])
    (im.transpose(Image.FLIP_TOP_BOTTOM) if flip else im).save(ART + name + ".png")
cap("lairPillarTop", False)
cap("lairPillarBase", True)

im, d = new()               # A moon crystal in a silver claw
d.arc((5, 9, 26, 29), 20, 160, fill=STEEL[3], width=2)
d.rectangle((15, 27, 16, 31), fill=STEEL[2])
d.polygon([(16, 2), (22, 10), (20, 24), (12, 24), (9, 10)], fill=VIOLET[3])
d.polygon([(16, 2), (9, 10), (12, 24), (15, 24)], fill=VIOLET[4])
d.line((16, 3, 16, 23), fill=(255, 255, 255))
save(im, "lairMoonlamp", VIOLET[1])

im, d = new()               # A tapestry with a horned head on it
d.rectangle((4, 1, 27, 3), fill=STEEL[3])
d.polygon([(6, 4), (25, 4), (25, 30), (20, 27), (16, 31), (11, 27), (6, 30)], fill=(48, 40, 88))
d.line((7, 4, 7, 28), fill=(86, 74, 140))
d.line((24, 4, 24, 28), fill=(30, 24, 58))
d.polygon([(12, 24), (12, 16), (15, 12), (19, 13), (22, 18), (20, 20), (17, 18), (17, 24)], fill=(214, 206, 236))
d.line((18, 13, 22, 6), fill=GOLD[4])
d.line((12, 13, 10, 20), fill=VIOLET[3], width=2)
d.point((18, 16), fill=VIOLET[0])
save(im, "lairTapestry", (18, 14, 36))

big = Image.new("RGBA", (64, 64), (0, 0, 0, 0))     # A round window with the moon in it, two by two tiles
d = ImageDraw.Draw(big)
d.ellipse((1, 1, 62, 62), fill=LAIR[3], outline=LAIR[0])
d.ellipse((5, 5, 58, 58), fill=LAIR[1])
d.ellipse((8, 8, 55, 55), fill=(38, 32, 84))
d.ellipse((15, 13, 49, 47), fill=(236, 230, 255))
d.ellipse((24, 9, 56, 41), fill=(38, 32, 84))
for x, y in ((41, 20), (36, 31), (46, 33), (20, 50), (44, 49), (33, 17)):
    d.point((x, y), fill=(255, 255, 255))
    d.point((x + 1, y), fill=VIOLET[3])
d.line((31, 8, 31, 55), fill=LAIR[2], width=2)
d.line((8, 31, 55, 31), fill=LAIR[2], width=2)
d.arc((1, 1, 62, 62), 180, 290, fill=LAIR[4])
for i in range(4):
    big.crop((i % 2 * 32, i // 2 * 32, i % 2 * 32 + 32, i // 2 * 32 + 32)).save(ART + "lairMoon%d.png" % (i + 1))
