"""Draws the bed(edit the png by hand after): assets/art32/machines/bed.png, two tiles wide. Running it again overwrites
it. Run it from the project folder with a Python that has Pillow."""
from PIL import Image

OUT = (30, 20, 26, 255)
WOOD = [(88, 56, 34), (122, 80, 46), (156, 106, 62), (190, 138, 84)]
CLOTH = [(62, 34, 104), (92, 54, 146), (124, 80, 184), (164, 122, 220)]
LINEN = [(170, 160, 150), (206, 198, 184), (232, 226, 212), (250, 246, 236)]
GOLD = [(160, 106, 24), (216, 154, 44), (244, 200, 84)]

im = Image.new("RGBA", (64, 32))
px = im.load()


def put(x, y, c):
    px[x, y] = c + (255,)


def box(x0, y0, x1, y1, ramp):
    # Lit from the top left
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(x, y, ramp[3 if y == y0 else 2 if x == x0 or y == y0 + 1 else 0 if y == y1 or x == x1 else 1])


box(2, 3, 6, 30, WOOD)              # Head board, taller than the foot
box(57, 12, 61, 30, WOOD)
for x, y in ((3, 1), (58, 10)):     # A knob on each post
    box(x, y, x + 2, y + 2, GOLD + [GOLD[2]])
box(7, 23, 56, 27, WOOD)            # The side board
for x in range(12, 54, 7):          # Grain
    for i in range(4):
        put(x + i, 25, WOOD[0])
box(7, 18, 56, 22, LINEN)           # Mattress
for y in range(11, 19):             # Pillow, rounded
    for x in range(8, 21):
        if (x in (8, 20)) and y in (11, 12, 18):
            continue
        put(x, y, LINEN[3 if y <= 12 else 2 if x < 17 and y < 17 else 1 if y < 18 else 0])
for x in range(20, 57):             # Blanket: a soft hump that hangs over the side
    top = 14 if 24 < x < 50 else 15 if 21 < x < 54 else 16
    hem = 24 + (1 if x % 8 < 4 else 0)
    for y in range(top, hem + 1):
        fold = (x + y // 3) % 11 == 0
        put(x, y, CLOTH[3 if y == top else 0 if fold or y == hem else 2 if y < top + 4 else 1])
for x in range(20, 24):             # The sheet folded over its edge
    for y in range(16 if x < 22 else 15, 25):
        put(x, y, LINEN[3 if y < 18 else 2 if x < 23 else 1])
for cx in (32, 42, 51):             # Small gold stars
    for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
        put(cx + dx, 19 + dy, GOLD[2 if (dx, dy) == (0, 0) else 1])

src = im.copy().load()
for y in range(32):
    for x in range(64):
        if src[x, y][3] == 0 and any(0 <= a < 64 and 0 <= b < 32 and src[a, b][3] for a, b in ((x-1, y), (x+1, y), (x, y-1), (x, y+1))):
            px[x, y] = OUT
im.save("assets/art32/machines/bed.png")
