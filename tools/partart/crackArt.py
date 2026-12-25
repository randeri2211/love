# Draws the cracks of damaged blocks(assets/art32/tiles/crack1-3.png, see Map:drawCracks), from the project folder:
#   python tools/partart/crackArt.py
# Each stage holds the one before it, so a block's cracks grow as it loses health
import random
from PIL import Image

DARK = (12, 9, 15, 255)
LIGHT = (255, 255, 255, 135)    # Under every crack, so it shows on dark blocks and between the seams of stone
CENTER = (15, 16)
random.seed(11)


def walk(x, y, dx, dy, n):
    points = []
    for i in range(n):
        points.append((round(x), round(y)))
        if random.random() < .38:
            dx, dy = dx + random.uniform(-.8, .8), dy + random.uniform(-.8, .8)
        m = max(abs(dx), abs(dy), .01)
        x += dx / m
        y += dy / m
    return points


stages = [
    [walk(*CENTER, -1, -.7, 11), walk(*CENTER, .9, .6, 10), walk(*CENTER, .3, -1, 9)],
    [walk(7, 11, -1, .2, 9), walk(23, 21, .5, 1, 12), walk(17, 10, .7, -1, 11), walk(*CENTER, -.6, 1, 10)],
    [walk(9, 26, -.7, .6, 9), walk(20, 18, 1, -.4, 13), walk(5, 12, -.2, -1, 12), walk(11, 21, -1, -.1, 11),
     walk(23, 4, 1, .6, 9), walk(22, 28, -1, .1, 8)],
]
image = Image.new("RGBA", (32, 32))
for i, stage in enumerate(stages):
    dark = set()
    for points in stage:
        for j, (x, y) in enumerate(points):
            if 0 <= x < 32 and 0 <= y < 32:
                dark.add((x, y))
                if j < (5, 4, 6)[i] and x < 31:     # They start thick and get thin
                    dark.add((x + 1, y))
    for spot in dark:
        image.putpixel(spot, DARK)
    for x, y in dark:
        if y < 31 and image.getpixel((x, y + 1))[3] == 0:
            image.putpixel((x, y + 1), LIGHT)
    image.save(f"assets/art32/tiles/crack{i + 1}.png")
