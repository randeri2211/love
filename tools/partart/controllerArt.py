"""Draws the Mana Controller and the Remote Node(assets/art32/machines) and the Automaton Cores(assets/art32/icons) with code. Placeholder art, edit
the pngs by hand after: running it again overwrites them. Run it from the project folder with a Python that has Pillow.
The glass and the slot lights are where blocks/manaController.lua and blocks/remoteNode.lua fill them(asManaNode, LIGHTS)."""
import math
from PIL import Image

ART = "assets/art32/"
OUT = (18, 16, 26, 255)
STONE = [(40, 34, 56), (60, 52, 80), (84, 76, 106), (120, 112, 140)]
VIOLET = [(58, 36, 100), (92, 58, 156), (138, 92, 210), (206, 176, 255)]
METALS = {
    "copper": [(70, 34, 18), (140, 76, 40), (190, 112, 62), (240, 178, 124)],
    "iron": [(62, 60, 60), (112, 109, 107), (166, 162, 158), (232, 230, 226)],
    "arcanite": [(20, 52, 78), (40, 116, 150), (84, 186, 214), (196, 246, 252)],
}
GLASS = (13, 15, 28, 255)
RUNE = [(38, 104, 150), (92, 206, 246), (212, 250, 255)]
WINDOW = (22, 16, 20, 24)
NODE_GLASS = (11, 8, 10, 14)
LIGHTS = [(10, 18), (10, 28), (10, 38), (50, 18), (50, 28), (50, 38)]


def box(px, x, y, w, h, ramp, deep=False):
    """A block of stone or metal lit from the top left"""
    for j in range(y, y + h):
        for i in range(x, x + w):
            edge = i in (x, x + w - 1) or j in (y, y + h - 1)
            shade = 1
            if j == y + 1 and not edge or i == x + 1 and not edge:
                shade = 3 if j == y + 1 and i < x + w * 0.6 else 2
            elif i == x + w - 2 or j == y + h - 2:
                shade = 0
            px[i, j] = OUT if edge else ramp[shade] + (255,)


def outline(im):
    src, px = im.copy().load(), im.load()
    w, h = im.size
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0 and any(0 <= x + a < w and 0 <= y + b < h and src[x + a, y + b][3] > 0 and src[x + a, y + b] != OUT
                                         for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                px[x, y] = OUT


def controller():
    im = Image.new("RGBA", (64, 64))
    px = im.load()
    box(px, 2, 56, 60, 8, STONE)                # Steps
    box(px, 6, 49, 52, 8, STONE)
    for x in (6, 46):                           # A pillar of slots on each side
        box(px, x, 12, 12, 38, STONE)
        box(px, x - 1, 8, 14, 6, VIOLET)
    for y in range(6, 50):                      # The middle, an arch over the glass
        half = 16 if y > 13 else 16 - max(0, 11 - y) * 2
        for x in range(32 - half, 32 + half):
            px[x, y] = STONE[2 if x < 26 and y < 40 else 1] + (255,)
    wx, wy, ww, wh = WINDOW
    for y in range(wy - 3, wy + wh + 3):        # Its frame
        for x in range(wx - 3, wx + ww + 3):
            d = min(x - (wx - 3), wx + ww + 2 - x, y - (wy - 3), wy + wh + 2 - y)
            lit = x - wx < 0 and y < wy + wh or y < wy
            px[x, y] = GLASS if d >= 3 else OUT if d == 2 else VIOLET[(3 if d == 1 else 2) if lit else (1 if d == 1 else 0)] + (255,)
    for y in range(10):                         # A crystal on top
        half = min(y, 4) + 1 if y < 8 else 3
        for x in range(32 - half, 32 + half):
            px[x, y + 1] = RUNE[2 if x < 31 and y < 6 else 1 if x < 33 else 0] + (255,)
    for lx, ly in LIGHTS:                       # Slots, dark until a core is in
        for y in range(ly - 2, ly + 6):
            for x in range(lx - 2, lx + 6):
                d = min(x - lx + 2, lx + 5 - x, y - ly + 2, ly + 5 - y)
                px[x, y] = GLASS if d >= 2 else OUT if d == 1 else VIOLET[2 if x < lx + 2 and y < ly + 2 else 1] + (255,)
    for i, x in enumerate(range(20, 44, 4)):    # Runes along the foot
        for y in (52, 53):
            px[x + i % 2, y] = RUNE[1 - (y - 52)] + (255,)
    outline(im)
    im.save(ART + "machines/manaController.png")


def remote():
    im = Image.new("RGBA", (32, 64))
    px = im.load()
    box(px, 3, 57, 26, 7, STONE)                # Foot
    box(px, 7, 51, 18, 7, STONE)
    for y in range(28, 52):                     # A pillar that gets thinner
        half = 5 if y > 40 else 4
        for x in range(16 - half, 16 + half):
            px[x, y] = STONE[3 if x == 16 - half else 2 if x < 15 else 0 if x == 15 + half else 1] + (255,)
    for y in (33, 41, 47):                      # Arcanite bands, with a rune between them
        for x in range(10, 22):
            for j in (0, 1):
                px[x, y + j] = METALS["arcanite"][(3 if x < 15 else 2) - j] + (255,)
    for y in range(36, 40):
        px[15, y] = RUNE[2] + (255,)
        px[16, y] = RUNE[1] + (255,)
    gx, gy, gw, gh = NODE_GLASS
    for y in range(4, 29):                      # Two horns of arcanite hold the glass
        for side in (-1, 1):
            out = 10 if 9 < y < 22 else 10 - max(0, 9 - y) // 2 - max(0, y - 22)
            for k in range(3):
                x = int(15.5 + side * (out - k + 0.5))
                if out - k > 0:
                    px[x, y] = METALS["arcanite"][(3 if k == 0 else 2) if side < 0 else (1 if k < 2 else 2)] + (255,)
    for y in range(gy - 1, gy + gh + 1):
        for x in range(gx - 1, gx + gw + 1):
            edge = x in (gx - 1, gx + gw) or y in (gy - 1, gy + gh)
            px[x, y] = OUT if edge else GLASS
    outline(im)
    im.save(ART + "machines/remoteNode.png")


def core(metal):
    ramp = METALS[metal]
    im = Image.new("RGBA", (32, 32))
    px = im.load()
    c = 15.5
    for y in range(32):
        for x in range(32):
            dx, dy = x - c, y - c
            r, a = math.hypot(dx, dy), math.atan2(dy, dx)
            tooth = abs(((a / (math.pi / 4) + 0.5) % 1) - 0.5) < 0.24      # Eight lugs around the shell
            if r <= (13.6 if tooth else 12):
                light = (-dx - dy) / 17
                shade = 3 if light > 0.72 else 2 if light > 0.05 else 1 if light > -0.7 else 0
                px[x, y] = ramp[shade] + (255,)
            if 7.2 < r <= 8.6:
                px[x, y] = OUT
            elif r <= 7.2:
                px[x, y] = GLASS
                if 4.6 < r <= 6.2:
                    px[x, y] = RUNE[1 if dx + dy < 3 else 0] + (255,)
                elif abs(dx) < 1.2 and abs(dy) < 3.4:       # The mark automatons are bound with
                    px[x, y] = RUNE[2 if dx < 0 else 1] + (255,)
    outline(im)
    im.save(ART + "icons/" + metal + "AutomatonCore.png")


controller()
remote()
for name in METALS:
    core(name)
