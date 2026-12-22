"""Draws the tiles of the Ice Phoenix's fortress(placeholder art, edit the pngs by hand after), creatureArt.py draws the
phoenix: tiles/lairIce.png, lairIceLamp.png, lairCrystal.png and birdNest.png, icons/egg.png in assets/art32.
Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
import math, os, random
from PIL import Image, ImageDraw

ART = "assets/art32/"
ICE = [(24, 44, 92), (44, 88, 156), (84, 148, 212), (142, 204, 240), (206, 238, 252), (246, 254, 255)]
OUTLINE = (14, 22, 52)


def tiles():
    rnd = random.Random(6)
    ice = Image.new("RGB", (32, 32))
    base = [(38, 62, 104), (58, 92, 142), (78, 118, 168), (118, 164, 206)]
    for y in range(32):
        for x in range(32):
            row = y // 16
            bx, by = (x + row * 8) % 16, y % 16
            c = base[0] if by == 15 or bx == 15 else base[3] if by == 0 or bx == 0 else base[2] if (bx + by) % 11 < 2 else base[1]
            ice.putpixel((x, y), tuple(v + rnd.randint(-4, 4) for v in c))
    lamp = ice.copy()
    for y in range(32):
        for x in range(32):
            r = abs(x - 15.5) + abs(y - 15.5)
            if r < 12:
                lamp.putpixel((x, y), base[0] if r > 10 else ICE[3] if r > 7 else ICE[4] if r > 4 else ICE[5])
    crystal = Image.new("RGBA", (32, 32))
    for cx, cy, w, h in ((10, 19, 4, 8), (22, 18, 4, 9), (16, 15, 6, 13)):      # Three points, the big one in front
        for y in range(32):
            for x in range(32):
                r = abs(x - cx) / w + abs(y - cy) / h
                if r <= 1:
                    crystal.putpixel((x, y), (OUTLINE if r > .82 else ICE[5] if x < cx and r < .5 else ICE[4] if x < cx else ICE[3]) + (255,))
    sheet = Image.open(ART + "blocks.png").convert("RGBA")
    order = 24                      # pineLeaves in TILE_ORDER(assets/assetLoader), 34 art pixels a cell
    nest = sheet.crop((order * 34, 0, order * 34 + 32, 32))
    d = ImageDraw.Draw(nest)
    for x, tone in ((15, 5),):
        d.ellipse((x - 4, 9, x + 5, 21), fill=(60, 60, 80, 255))
        d.ellipse((x - 3, 10, x + 4, 20), fill=((232, 222, 200) if tone == 4 else (250, 244, 228)) + (255,))
    for y in range(17, 28):
        half = 14 - max(0, y - 20) * 1.1
        for x in range(32):
            if abs(x - 15.5) <= half:
                edge = abs(x - 15.5) > half - 1 or y == 27
                nest.putpixel((x, y), ((58, 38, 24) if edge else rnd.choice([(150, 108, 62), (120, 82, 46), (92, 62, 36)])) + (255,))
    icon = Image.new("RGBA", (32, 32))
    for y in range(32):             # Grey, the item tints it
        for x in range(32):
            dx, dy = (x - 15.5) / 9.5, (y - 17) / 13
            r = math.hypot(dx * (1 - .22 * dy), dy)
            if r <= 1:
                light = .75 - .3 * dx - .3 * dy
                v = 60 if r > .88 else 255 if light > .95 else 225 if light > .6 else 180
                icon.putpixel((x, y), (v, v, v, 255))
    for folder in ("tiles", "icons"):
        os.makedirs(ART + folder, exist_ok=True)
    ice.save(ART + "tiles/lairIce.png")
    lamp.save(ART + "tiles/lairIceLamp.png")
    crystal.save(ART + "tiles/lairCrystal.png")
    nest.save(ART + "tiles/birdNest.png")
    icon.save(ART + "icons/egg.png")


if __name__ == "__main__":
    tiles()
