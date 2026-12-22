"""Draws the icons of the trinkets with a perk(placeholder art, edit the pngs by hand after): icons/<name>.png in
assets/art32, 32 pixels. Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math
from PIL import Image, ImageDraw

OUT = "assets/art32/icons/"
LINE = (24, 20, 30, 255)
GOLD = [(140, 92, 30), (208, 152, 48), (250, 212, 104)]
COPPER = [(120, 60, 34), (188, 104, 58), (240, 164, 104)]
IRON = [(76, 80, 96), (132, 138, 156), (200, 206, 220)]
WOOD = [(78, 52, 34), (128, 88, 54), (176, 130, 82)]


def shade(pal, t):
    return tuple(pal[0 if t < 0.34 else 1 if t < 0.7 else 2]) + (255,)


def fill(img, inside, pal, box=(0, 0, 32, 32)):
    """A shape lit from the top left, inside(x, y) says where it is"""
    x0, y0, x1, y1 = box
    for y in range(y0, y1):
        for x in range(x0, x1):
            if inside(x + 0.5, y + 0.5):
                t = 1 - ((x - x0) / (x1 - x0) + (y - y0) / (y1 - y0)) / 2
                img.putpixel((x, y), shade(pal, t))


def outline(img):
    out = img.copy()
    for y in range(32):
        for x in range(32):
            if img.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if 0 <= x + dx < 32 and 0 <= y + dy < 32 and img.getpixel((x + dx, y + dy))[3] > 0:
                        out.putpixel((x, y), LINE)
                        break
    return out


def disc(cx, cy, r, hole=0):
    return lambda x, y: hole ** 2 <= (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def poly(points):
    mask = Image.new("L", (32, 32))
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return lambda x, y: mask.getpixel((int(x), int(y))) > 0


def dots(img, color, spots):
    for x, y in spots:
        img.putpixel((x, y), tuple(color) + (255,))


def cord(img, top=3, to=11):
    d = ImageDraw.Draw(img)
    d.line([(9, top), (15, to)], fill=(150, 120, 84, 255), width=1)
    d.line([(22, top), (16, to)], fill=(150, 120, 84, 255), width=1)


def fireflyLantern(img):
    fill(img, disc(16, 7, 4, 2.6), IRON, (11, 2, 21, 9))
    fill(img, poly([(9, 9), (22, 9), (20, 12), (11, 12)]), WOOD)
    fill(img, poly([(10, 13), (21, 13), (21, 24), (10, 24)]), [(60, 84, 48), (112, 146, 62), (176, 200, 96)])
    fill(img, poly([(9, 25), (22, 25), (22, 28), (9, 28)]), WOOD)
    for x, y in ((13, 16), (18, 19), (14, 22)):
        fill(img, disc(x + 0.5, y + 0.5, 1.6), [(255, 240, 130)] * 3)
        dots(img, (255, 255, 230), [(x, y)])


def magpieCharm(img):
    # A black and white feather holding a gold ring
    fill(img, poly([(23, 3), (27, 6), (24, 15), (14, 23), (11, 20), (15, 9)]), [(30, 34, 52), (52, 60, 92), (90, 110, 160)])
    fill(img, poly([(14, 14), (19, 17), (13, 23), (10, 20)]), [(190, 196, 208), (226, 230, 238), (250, 250, 255)])
    ImageDraw.Draw(img).line([(25, 5), (8, 25)], fill=(220, 220, 230, 255))
    fill(img, disc(8.5, 24.5, 5, 2.6), GOLD, (3, 19, 14, 30))


def marshTreads(img):
    # Woven soles, side by side
    for ox in (4, 17):
        fill(img, lambda x, y: ((x - ox - 5.5) / (5.5 if y < 16 else 4.6)) ** 2 + ((y - 16) / 12) ** 2 <= 1, [(70, 78, 40), (116, 124, 62), (168, 170, 96)], (ox, 3, ox + 11, 29))
        for y in range(6, 27, 3):
            for x in range(ox + 2, ox + 9):
                if img.getpixel((x, y))[3]:
                    img.putpixel((x, y), (62, 66, 36, 255))
        ImageDraw.Draw(img).line([(ox + 1, 12), (ox + 5, 8), (ox + 9, 12)], fill=(206, 188, 130, 255), width=2)


def wingBrace(img):
    fill(img, poly([(15, 14), (3, 5), (2, 20), (6, 17), (8, 22), (11, 18), (15, 22)]), [(64, 50, 72), (98, 78, 108), (144, 120, 152)])
    fill(img, poly([(17, 14), (29, 5), (30, 20), (26, 17), (24, 22), (21, 18), (17, 22)]), [(56, 44, 64), (86, 68, 96), (122, 100, 132)])
    fill(img, poly([(13, 10), (19, 10), (19, 26), (13, 26)]), COPPER, (13, 10, 20, 27))
    dots(img, (255, 214, 170), [(14, 12), (14, 23)])


def driftSeed(img):
    d = ImageDraw.Draw(img)
    for a in range(-80, 81, 20):
        x, y = 16 + 11 * math.sin(math.radians(a)), 15 - 11 * math.cos(math.radians(a))
        d.line([(16, 17), (x, y)], fill=(206, 214, 204, 255))
        fill(img, disc(x, y, 1.8), [(230, 236, 226), (244, 248, 240), (255, 255, 255)])
    d.line([(16, 16), (16, 23)], fill=(168, 176, 120, 255))
    fill(img, lambda x, y: ((x - 16.5) / 2.6) ** 2 + ((y - 26) / 4) ** 2 <= 1, WOOD, (13, 21, 20, 31))


def plumbLine(img):
    fill(img, poly([(8, 3), (23, 3), (23, 7), (8, 7)]), WOOD)
    ImageDraw.Draw(img).line([(16, 8), (16, 16)], fill=(222, 208, 170, 255))
    fill(img, poly([(12, 16), (20, 16), (21, 21), (16, 30), (11, 21)]), COPPER, (11, 16, 22, 31))


def prospectorsLoupe(img):
    fill(img, disc(13, 13, 10, 7.4), GOLD, (3, 3, 24, 24))
    fill(img, disc(13, 13, 7.4), [(50, 60, 84), (72, 92, 124), (120, 150, 186)], (5, 5, 21, 21))
    fill(img, poly([(20, 20), (22, 18), (29, 26), (27, 29)]), WOOD, (19, 18, 31, 30))
    for x, y, c in ((11, 13, (242, 160, 100)), (15, 11, (120, 226, 255)), (14, 17, (255, 220, 110))):
        dots(img, c, [(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)])
    dots(img, (255, 255, 255), [(9, 9), (10, 8), (8, 10)])


def scholarsLens(img):
    fill(img, disc(15, 13, 9, 6.6), IRON, (5, 3, 25, 23))
    fill(img, disc(15, 13, 6.6), [(116, 96, 180), (156, 136, 220), (208, 196, 250)], (8, 6, 22, 20))
    d = ImageDraw.Draw(img)
    d.line([(12, 15), (15, 9), (18, 15), (12, 15)], fill=(250, 244, 255, 255))
    d.line([(22, 20), (25, 24), (23, 28), (26, 30)], fill=(200, 206, 220, 255))


def stillwaterPendant(img):
    cord(img)
    fill(img, lambda x, y: (x - 16) ** 2 + (y - 21) ** 2 <= 64 if y >= 18 else abs(x - 16) <= (y - 10) * 0.95, [(28, 72, 128), (52, 126, 186), (124, 204, 236)], (8, 10, 25, 30))
    d = ImageDraw.Draw(img)
    d.arc([(11, 20), (21, 25)], 200, 340, fill=(208, 244, 255, 255))
    d.arc([(12, 23), (20, 27)], 200, 340, fill=(160, 224, 246, 255))


def anchorStone(img):
    fill(img, disc(16, 6, 4, 1.8), IRON, (12, 2, 21, 11))
    fill(img, poly([(14, 10), (18, 10), (18, 27), (14, 27)]), IRON, (14, 10, 19, 28))
    fill(img, poly([(8, 11), (24, 11), (24, 14), (8, 14)]), IRON)
    fill(img, lambda x, y: y > 18 and 7.5 ** 2 <= (x - 16) ** 2 + (y - 18) ** 2 <= 11.5 ** 2, IRON, (4, 18, 28, 31))
    fill(img, disc(16, 19, 3), [(70, 60, 56), (108, 96, 88), (150, 138, 126)], (12, 15, 20, 23))


def bloodQuill(img):
    fill(img, poly([(28, 2), (29, 9), (20, 19), (13, 23), (12, 20), (19, 8)]), [(112, 16, 34), (178, 34, 48), (232, 92, 88)])
    ImageDraw.Draw(img).line([(26, 5), (9, 26)], fill=(250, 214, 190, 255))
    fill(img, poly([(8, 23), (12, 25), (6, 30)]), GOLD, (5, 22, 13, 31))
    fill(img, disc(17, 28, 1.7), [(200, 24, 40)] * 3)


def clearBell(img):
    fill(img, disc(16, 5, 3, 1.4), GOLD, (12, 2, 20, 9))
    fill(img, lambda x, y: abs(x - 16) <= 5.5 + max(0, y - 17) * 0.75 if y >= 13 else (x - 16) ** 2 + (y - 13) ** 2 <= 5.5 ** 2, GOLD, (6, 7, 27, 24))
    fill(img, disc(16, 26, 2.4), GOLD, (13, 24, 19, 29))
    dots(img, (200, 244, 255), [(5, 9), (4, 12), (26, 9), (27, 12), (12, 12), (12, 13), (11, 15)])


def undyingCoal(img):
    fill(img, poly([(7, 15), (12, 10), (20, 9), (26, 16), (24, 25), (15, 29), (8, 25)]), [(28, 24, 32), (48, 42, 50), (78, 68, 76)])
    d = ImageDraw.Draw(img)
    d.line([(10, 17), (14, 20), (13, 26)], fill=(255, 120, 30, 255), width=2)
    d.line([(14, 20), (20, 17), (23, 20)], fill=(255, 150, 40, 255), width=2)
    d.line([(20, 17), (18, 11)], fill=(255, 196, 80, 255))
    dots(img, (255, 236, 150), [(14, 20), (20, 17), (11, 18)])
    fill(img, poly([(15, 9), (13, 5), (17, 1), (17, 5), (20, 6), (18, 10)]), [(230, 80, 20), (255, 150, 40), (255, 226, 120)], (13, 1, 21, 11))


def metronome(img):
    fill(img, poly([(13, 4), (18, 4), (24, 27), (7, 27)]), [(40, 84, 116), (66, 140, 176), (126, 214, 236)])
    fill(img, poly([(14, 9), (17, 9), (20, 22), (11, 22)]), [(30, 34, 52)] * 3)
    ImageDraw.Draw(img).line([(15, 22), (21, 8)], fill=(250, 226, 140, 255))
    fill(img, disc(19, 13, 2), GOLD, (16, 10, 22, 16))
    fill(img, poly([(5, 27), (26, 27), (26, 30), (5, 30)]), IRON)


sheet = Image.new("RGBA", (14 * 68, 72), (52, 48, 64, 255))
for i, draw in enumerate((fireflyLantern, magpieCharm, marshTreads, wingBrace, driftSeed, plumbLine, prospectorsLoupe,
                          scholarsLens, stillwaterPendant, anchorStone, bloodQuill, clearBell, undyingCoal, metronome)):
    img = Image.new("RGBA", (32, 32))
    draw(img)
    img = outline(img)
    img.save(OUT + draw.__name__ + ".png")
    sheet.alpha_composite(img.resize((64, 64), Image.NEAREST), (i * 68 + 2, 4))
import sys
if len(sys.argv) > 1:
    sheet.save(sys.argv[1])     # All of them side by side, for a look
