"""Draws the art of the knights' castle(placeholder art, edit the pngs by hand after): creatures/lance, greatsword, throne
and throneLord, armor/knightlord(made from iron.png), tiles/castleStone, castleSconce and castleBanner in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
STEEL = [(20, 22, 30), (74, 80, 96), (116, 124, 144), (168, 176, 194), (232, 236, 246)]
WOOD = [(42, 14, 14), (94, 30, 28), (138, 48, 42), (174, 74, 60), (216, 122, 98)]
GOLD = [(74, 46, 8), (160, 106, 24), (216, 154, 44), (244, 200, 84), (255, 240, 176)]
CLOTH = [(40, 8, 14), (98, 18, 28), (142, 28, 38), (180, 44, 50)]
STONE = [(34, 32, 40), (66, 64, 76), (88, 86, 98), (108, 106, 118), (130, 128, 138)]
rnd = random.Random(7)


def new(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def outline(im, color):
    src, w, h = im.copy().load(), im.width, im.height
    px = im.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0 and any(0 <= a < w and 0 <= b < h and src[a, b][3] for a, b in ((x-1, y), (x+1, y), (x, y-1), (x, y+1))):
                px[x, y] = color + (255,)


def rod(im, x0, x1, cy, r0, r1, pal):
    for x in range(x0, x1):
        r = r0 + (r1 - r0) * (x - x0) / max(1, x1 - x0 - 1)
        for y in range(im.height):
            d = (y + .5 - cy) / max(r, .01)
            if abs(d) <= 1:
                im.putpixel((x, y), pal[4 if d < -.6 else 3 if d < -.1 else 2 if d < .5 else 1] + (255,))


# The lance: 32 pixels of grip, 32 of shaft that are stretched(so the same all along), the head
im = new(100, 18)
rod(im, 1, 5, 9, 3.4, 3.4, STEEL)
rod(im, 5, 66, 9, 2.6, 2.6, WOOD)
for x in range(20, 27):
    rod(im, x, x + 1, 9, 2.9, 2.9, GOLD if x in (20, 26) else CLOTH + [CLOTH[3]])
rod(im, 28, 32, 9, 7.6, 3, STEEL)           # The guard over the hand
rod(im, 64, 69, 9, 4, 4, GOLD)
rod(im, 69, 98, 9, 4.6, .6, STEEL)
outline(im, STEEL[0])
im.save(ART + "creatures/lance.png")

# The greatsword
im = new(92, 22)
rod(im, 1, 5, 11, 3.4, 3.4, GOLD)
rod(im, 5, 22, 11, 1.8, 1.8, CLOTH + [CLOTH[3]])
for y in range(2, 20):
    for x in range(22, 26):
        im.putpixel((x, y), GOLD[4 if x == 22 else 3 if y < 11 else 2] + (255,))
for x in range(26, 90):
    r = 5 if x < 78 else 5 * (90 - x) / 12
    for y in range(22):
        d = y + .5 - 11
        if abs(d) <= r:
            im.putpixel((x, y), STEEL[1 if abs(d) < 1 and x < 74 else 4 if d < -r + 1.6 else 3 if d < 0 else 2] + (255,))
outline(im, STEEL[0])
im.save(ART + "creatures/greatsword.png")

# The Lord's armor: iron turned dark, its bright edges gold, a crown on the helm and a red cape down his back
iron = Image.open(ART + "armor/iron.png").convert("RGBA")
im = new(*iron.size)
for y in range(iron.height):
    for x in range(iron.width):
        r, g, b, a = iron.getpixel((x, y))
        if a:
            v = (r + g + b) / 3
            c = GOLD[3] if v > 222 else GOLD[2] if v > 196 else tuple(int(k * (.3 + v / 520)) for k in (112, 116, 150)) if v > 40 else (14, 12, 20)
            im.putpixel((x, y), c + (a,))
d = ImageDraw.Draw(im)
for x in (12, 20, 28, 36):                  # The head's cell is 48 wide, the skull starts 8 down
    d.polygon([(x - 4, 17), (x, 5), (x + 4, 17)], fill=GOLD[3], outline=GOLD[0])
d.rectangle((9, 15, 39, 19), fill=GOLD[2], outline=GOLD[0])
for x in (14, 24, 34):
    d.rectangle((x, 16, x + 2, 18), fill=CLOTH[3])
px = im.load()
for y in range(10, 56):                     # The torso's cell starts at 48, its back is the left side
    wide = 3 + (y - 10) * .2
    for x in range(int(60 - wide), 60):
        if 48 <= x and px[x, y][3] == 0 or (x < 58 and 48 <= x):
            px[x, y] = CLOTH[1 if x < 60 - wide + 1.5 else 3 if x % 5 == 0 else 2] + (255,)
im.save(ART + "armor/knightlord.png")

# Castle stone: big cut blocks, two rows a tile
im = new(32, 32)
for y in range(32):
    for x in range(32):
        row = y // 16
        bx = (x + 8 * row) % 32
        by = y % 16
        c = 2
        if by == 15 or bx == 31:
            c = 0
        elif by == 0 or bx == 0:
            c = 4
        elif by >= 13 or bx >= 29:
            c = 1
        elif rnd.random() < .12:
            c = 3 if rnd.random() < .5 else 1
        im.putpixel((x, y), STONE[c] + (255,))
im.save(ART + "tiles/castleStone.png")

# A sconce: an iron bracket and a flame
im = new(32, 32)
d = ImageDraw.Draw(im)
d.rectangle((14, 18, 17, 29), fill=STEEL[1])
d.rectangle((9, 16, 22, 19), fill=STEEL[2])
d.line((9, 16, 22, 16), fill=STEEL[3])
d.polygon([(10, 15), (11, 8), (14, 10), (16, 2), (19, 9), (21, 7), (21, 15)], fill=(230, 100, 30))
d.polygon([(12, 15), (14, 11), (16, 6), (18, 11), (19, 15)], fill=(255, 190, 70))
d.rectangle((15, 11, 16, 15), fill=(255, 245, 200))
outline(im, STEEL[0])
im.save(ART + "tiles/castleSconce.png")

# A banner with a sword on it
im = new(32, 32)
d = ImageDraw.Draw(im)
d.rectangle((3, 1, 28, 3), fill=GOLD[2])
d.polygon([(6, 4), (25, 4), (25, 30), (16, 24), (15, 24), (6, 30)], fill=CLOTH[2])
d.line((7, 4, 7, 28), fill=CLOTH[3])
d.line((24, 4, 24, 28), fill=CLOTH[1])
d.rectangle((15, 7, 16, 19), fill=GOLD[3])
d.rectangle((12, 15, 19, 16), fill=GOLD[3])
outline(im, CLOTH[0])
im.save(ART + "tiles/castleBanner.png")

# The throne from the side, facing left toward the way in: a tall back on the right, the seat a tile up
im = new(64, 96)
d = ImageDraw.Draw(im)
d.rectangle((4, 88, 60, 95), fill=STONE[2])
d.line((4, 88, 60, 88), fill=STONE[4])
d.rectangle((16, 72, 56, 87), fill=STONE[1])
d.rectangle((14, 68, 56, 73), fill=GOLD[2])
d.line((14, 68, 56, 68), fill=GOLD[4])
d.rectangle((18, 64, 48, 68), fill=CLOTH[2])
d.polygon([(48, 87), (48, 10), (53, 2), (58, 10), (58, 87)], fill=STONE[2])
d.rectangle((46, 16, 49, 67), fill=CLOTH[3])
d.line((58, 10, 58, 87), fill=GOLD[1])
d.polygon([(49, 10), (53, 0), (57, 10)], fill=GOLD[3])
d.rectangle((20, 76, 44, 85), outline=GOLD[1])
outline(im, STONE[0])
im.save(ART + "creatures/throne.png")

# And with the Lord on it: his parts from the skin and the armor, the leg bent at the knee(4 pixels a layout pixel)
skin = Image.open(ART + "skins/zombie.png").convert("RGBA")
armor = Image.open(ART + "armor/knightlord.png").convert("RGBA")
def part(box, *cells):
    x, y, w, h = box
    out = new((w + 4) * 4, (h + 4) * 4)
    out.alpha_composite(skin.crop((x * 4, y * 4, (x + w) * 4, (y + h) * 4)), (8, 8))
    for cx in cells:
        out.alpha_composite(armor.crop((cx * 4, 0, (cx + w + 4) * 4, min(64, (h + 4) * 4))))
    return out
head, torso = part((0, 0, 8, 8), 0), part((8, 0, 8, 11), 12)
arm, leg = part((16, 0, 3, 6), 24), part((19, 0, 4, 12), 31, 39)
fore = part((16, 6, 3, 6))
lord = new(120, 140)                        # Facing right, flipped at the end
hip = (40, 84)
lord.alpha_composite(torso, (hip[0] - 24, hip[1] - 52))
thigh, shin = leg.crop((0, 0, 32, 36)), leg.crop((0, 32, 32, 64))
lord.alpha_composite(shin, (hip[0] + 16, hip[1] - 6))
lord.alpha_composite(thigh.rotate(90, expand=True), (hip[0] - 8, hip[1] - 18))
lord.alpha_composite(head, (hip[0] - 24, hip[1] - 52 - 32))
lord.alpha_composite(fore.rotate(75, expand=True), (hip[0] + 0, hip[1] - 34))
lord.alpha_composite(arm, (hip[0] - 14, hip[1] - 50))
lord = lord.transpose(Image.FLIP_LEFT_RIGHT).resize((90, 105), Image.NEAREST)
full = new(88, 104)
sword = Image.open(ART + "creatures/greatsword.png").convert("RGBA").rotate(-90, expand=True)
full.alpha_composite(im, (12, 8))
full.alpha_composite(sword, (4, 104 - 92))
hx, hy = 90 - hip[0] * .75, hip[1] * .75    # The hip goes on the seat
full.paste(lord, (int(50 - hx), int(70 - hy)), lord)
full.save(ART + "creatures/throneLord.png")
