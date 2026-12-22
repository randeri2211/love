"""Draws the beetle's sheet(placeholder art, edit the png by hand after): creatures/beetle.png in assets/art32.
Running it again overwrites it. Run it from the project folder with a Python that has Pillow."""
from PIL import Image

W, H, GAP = 28, 18, 2       # 14 by 9 at the 16 pixel layout, a pixel between cells
OUT = (24, 18, 26, 255)
LEG = (58, 42, 44, 255)
BELLY = [(120, 92, 74, 255), (156, 122, 94, 255)]
# Shell dark to light: plains, desert, snow
SHELLS = [
    [(110, 24, 36), (164, 38, 46), (208, 66, 58), (244, 142, 112)],
    [(22, 56, 92), (30, 92, 132), (48, 138, 170), (140, 214, 220)],
    [(66, 52, 116), (96, 80, 160), (136, 124, 204), (206, 204, 246)],
]


def frame(shell, step, flipped):
    img = Image.new("RGBA", (W, H))
    px = img.load()
    cx, base, rx, ry = 12, 14, 10, 11       # The dome: its flat side on row base
    inside = lambda x, y: y <= base and ((x - cx) / rx) ** 2 + ((y - base) / ry) ** 2 <= 1
    for y in range(H):
        for x in range(W):
            if not inside(x, y):
                continue
            edge = not (inside(x - 1, y) and inside(x + 1, y) and inside(x, y - 1) and inside(x, y + 1))
            if edge:
                px[x, y] = OUT
            else:
                light = 0.62 - (x - cx) / rx * 0.22 - (y - base + ry * 0.55) / ry * 0.75
                px[x, y] = shell[max(0, min(3, int(light * 4)))] + (255,)
    for y in range(4, base):                # The seam of its wing covers, and two spots
        px[cx + 3 - (base - y) // 5, y] = shell[0] + (255,)
    for sx, sy in ((7, 9), (17, 8)):
        for i, j in ((0, 0), (1, 0), (0, 1), (1, 1)):
            px[sx + i, sy + j] = OUT
    px[8, 5] = px[9, 5] = px[8, 6] = (255, 255, 255, 255)
    for y in range(8, 15):                  # The head
        for x in range(20, 27):
            d = ((x - 22.5) / 3.7) ** 2 + ((y - 11.4) / 3.5) ** 2
            if d <= 1:
                px[x, y] = OUT if d > 0.55 else (74, 56, 66, 255)
    px[24, 10] = px[24, 11] = (255, 240, 190, 255)
    px[25, 7] = px[26, 6] = OUT             # A feeler
    for x in range(3, 22):                  # Belly line
        px[x, base] = BELLY[0]
    for i, x in enumerate((5, 11, 17)):     # Legs, every other one a step ahead
        lean = 1 if (i + step) % 2 == 0 else -1
        for k, dx in ((1, 0), (2, lean), (3, lean)):
            if base + k < H:
                px[x + dx, base + k] = LEG
                px[x + dx + 1, base + k] = LEG
    if flipped:
        turned = img.transpose(Image.FLIP_TOP_BOTTOM)
        img = Image.new("RGBA", (W, H))
        img.alpha_composite(turned, (0, 3))       # Resting on its shell
    return img


sheet = Image.new("RGBA", ((W + GAP) * 4, (H + GAP) * len(SHELLS)))
for r, shell in enumerate(SHELLS):
    for c, (step, flipped) in enumerate(((0, False), (1, False), (0, True), (1, True))):
        sheet.alpha_composite(frame(shell, step, flipped), (c * (W + GAP), r * (H + GAP)))
sheet.save("assets/art32/creatures/beetle.png")
