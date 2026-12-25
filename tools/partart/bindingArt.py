"""Binds the Binding Stones in metal: copper and arcanite ones from the iron one, as assets/art32/tiles/*.png(placeholder art,
edit the pngs by hand after). Running it again overwrites them. Run it from the project folder with a Python that has Pillow."""
from PIL import Image

ART = "assets/art32/tiles/"
COPPER = [(70, 34, 18), (140, 76, 40), (190, 112, 62), (226, 152, 96)]
STEEL = [(62, 60, 60), (112, 109, 107), (166, 162, 158), (222, 219, 214)]
ARCANITE = [(20, 52, 78), (40, 116, 150), (84, 186, 214), (176, 240, 250)]


def bind(metal, name):
    im = Image.open(ART + "ironBindingStone.png").convert("RGBA")
    src, px = im.copy().load(), im.load()
    def filled(x, y):
        return 0 <= x < 32 and 0 <= y < 32 and src[x, y][3] > 0
    rows = [y for y in range(32) if any(filled(x, y) for x in range(32))]
    top, bottom = rows[0], rows[-1]
    for y in range(32):
        for x in range(32):
            if not filled(x, y):
                continue
            edge = min((d for d in range(1, 5) if not (filled(x - d, y) and filled(x + d, y) and filled(x, y - d))), default=9)
            if edge == 1:
                continue                    # Its outline stays
            if edge <= 3 or y >= bottom - 3 and y < bottom:       # A band of metal along the edge and the foot
                shade = 3 if edge == 2 and x < 16 else 2 if x < 16 else 1
                px[x, y] = metal[shade if y < bottom - 1 else 0] + (255,)
    im.save(ART + name + ".png")


bind(COPPER, "copperBindingStone")
bind(ARCANITE, "arcaniteBindingStone")
bind(STEEL, "ironBindingStone")
