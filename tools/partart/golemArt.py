"""Draws the tiles of the Magma Golem's lair(placeholder art, edit the pngs by hand after), creatureArt.py draws the golem:
tiles/lairBasalt.png and tiles/magma.png in assets/art32. Running it again overwrites them.
Run it from the project folder with a Python that has Pillow."""
import math, os, random
from PIL import Image

ART = "assets/art32/"
ROCK = [(38, 33, 44), (56, 49, 62), (78, 68, 82), (104, 92, 106)]
GLOW = [(150, 38, 14), (236, 96, 22), (255, 178, 64), (255, 236, 150)]


def tiles():
    rnd = random.Random(3)
    basalt = Image.new("RGB", (32, 32))
    for y in range(32):
        for x in range(32):
            column = x // 8
            edge = x % 8 == 0 or (y + column * 9) % 16 == 0
            c = ROCK[0] if edge else ROCK[2 if x % 8 > 1 else 3]
            basalt.putpixel((x, y), tuple(max(0, min(255, v + rnd.randint(-5, 5))) for v in c))
    magma = Image.new("RGB", (32, 32))
    spots = [(rnd.uniform(0, 32), rnd.uniform(4, 32)) for _ in range(7)]
    for y in range(32):
        for x in range(32):
            ds = sorted(min(abs(x - a), 32 - abs(x - a)) ** 2 + (y - b) ** 2 for a, b in spots)
            edge = math.sqrt(ds[1]) - math.sqrt(ds[0])
            c = GLOW[3] if y < 2 else GLOW[2] if edge < 1.5 or y < 4 else GLOW[1] if edge < 4 else GLOW[0] if edge < 7 else ROCK[1]
            magma.putpixel((x, y), c)
    os.makedirs(ART + "tiles", exist_ok=True)
    basalt.save(ART + "tiles/lairBasalt.png")
    magma.save(ART + "tiles/magma.png")


if __name__ == "__main__":
    tiles()
