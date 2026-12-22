"""Draws the rod of the Storm Elemental's altar(placeholder art, edit the png by hand after), creatureArt.py draws the
elemental: machines/lightningRod.png in assets/art32. Running it again overwrites it. Run it from the project folder with a Python that has Pillow."""
import math
from PIL import Image, ImageDraw

ART = "assets/art32/"


def rod():
    """The altar's rod, 1 x 3 tiles: a copper pole on a foot, a coil, three rings and a ball under its point"""
    img = Image.new("RGBA", (32, 96))
    d = ImageDraw.Draw(img)
    out, dark, mid, lit, hot = [c + (255,) for c in ((44, 20, 22), (112, 52, 34), (190, 98, 54), (240, 158, 94), (255, 216, 164))]

    def bar(x1, y1, x2, y2):        # A round piece: dark edge, lit from the left
        d.rectangle((x1, y1, x2, y2), fill=out)
        for x in range(x1 + 1, x2):
            t = (x - x1) / (x2 - x1)
            d.line((x, y1 + 1, x, y2 - 1), fill=hot if .2 < t < .32 else lit if t < .42 else mid if t < .7 else dark)

    bar(13, 18, 18, 94)             # The pole
    bar(9, 84, 22, 89)              # The foot
    bar(5, 89, 26, 95)
    for y in range(62, 82, 4):      # The coil
        bar(11, y, 20, y + 3)
    for y, r in ((50, 7), (42, 6), (34, 5)):    # Rings, smaller going up
        bar(15 - r, y, 16 + r, y + 4)
    d.polygon(((15, 0), (16, 0), (19, 14), (12, 14)), fill=out)
    d.polygon(((15, 2), (16, 2), (17, 14), (13, 14)), fill=lit)
    d.line((15, 3, 14, 14), fill=hot)
    for y in range(13, 28):         # The ball
        for x in range(8, 24):
            r = math.hypot(x - 15.5, y - 20)
            if r <= 7.3:
                shade = math.hypot(x - 13, y - 17)
                img.putpixel((x, y), out if r > 6.3 else hot if shade < 1.6 else lit if shade < 4 else mid if shade < 7 else dark)
    img.save(ART + "machines/lightningRod.png")


if __name__ == "__main__":
    rod()
