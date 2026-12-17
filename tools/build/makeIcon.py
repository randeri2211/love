# Makes the game's icon(assets/icon.png for the window, tools/build/icon.ico for the exe): the infusion table's orb with
# the glyphs of its aura(Focus, Light, Repeat, see blocks/stationBlock.lua) circling it, in pixel art
# Run with any Python that has Pillow, from the game folder: python tools/build/makeIcon.py
import math
from PIL import Image, ImageDraw

BASE = 32                                   # The icon is drawn at 32 pixels, then scaled up without smoothing
MANA = (128, 133, 255)                      # MANA_GLYPH_COLOR in constants.lua
NIGHT = (30, 27, 48)
ORB_BOX = (26, 2, 38, 14)                   # The orb in machines/infusionTable.png
GLYPHS = {                                  # The rune glyphs(runes/*.lua), points in a -1 to 1 box
    "Focus": [("line", -0.85, -0.6, 0.38, 0), ("line", -0.85, 0.6, 0.38, 0), ("line", -0.85, 0, 0.38, 0), ("circle", 0.6, 0, 0.14)],
    "Light": [("circle", 0, 0, 0.32), ("line", 0, -0.55, 0, -0.9), ("line", 0.55, 0, 0.9, 0), ("line", 0, 0.55, 0, 0.9), ("line", -0.55, 0, -0.9, 0)],
    "Repeat": [("arc", 0, 0, 0.62, 0.5, 5.6), ("line", 0.46, -0.69, 0.48, -0.39, 0.19, -0.47), ("circle", 0, 0, 0.18)],
}


def glyph(draw, shapes, cx, cy, r, color):
    p = lambda x, y: (round(cx + x * r), round(cy + y * r))
    for s in shapes:
        if s[0] == "line":
            pts = [p(s[i], s[i + 1]) for i in range(1, len(s), 2)]
            draw.line(pts, fill=color, width=1)
        elif s[0] == "circle":
            x, y = p(s[1], s[2]); rr = max(1, round(s[3] * r))
            draw.ellipse((x - rr, y - rr, x + rr, y + rr), outline=color)
        elif s[0] == "arc":
            x, y = p(s[1], s[2]); rr = round(s[3] * r)
            draw.arc((x - rr, y - rr, x + rr, y + rr), math.degrees(s[4]), math.degrees(s[5]), fill=color)


def make():
    icon = Image.new("RGBA", (BASE, BASE))
    c = BASE / 2 - 0.5
    # A soft stepped mana glow behind the orb, like the aura's glow, see-through so the icon sits on any background
    for ring, alpha in ((10, 45), (8, 80), (6, 120)):     # Each step drawn alone, inner steps brighter
        step = Image.new("RGBA", (BASE, BASE))
        ImageDraw.Draw(step).ellipse((c - ring, c - ring, c + ring, c + ring), fill=MANA + (alpha,))
        icon.alpha_composite(step)
    # The glyphs around the orb, a third of a turn apart, with a dim halo a pixel out
    glyphs = Image.new("RGBA", (BASE, BASE)); gd = ImageDraw.Draw(glyphs)
    for i, name in enumerate(("Light", "Repeat", "Focus")):
        angle = -math.pi / 2 + i * 2 * math.pi / 3
        glyph(gd, GLYPHS[name], c + math.cos(angle) * 10.5, c + math.sin(angle) * 10.5, 5, MANA + (255,))
    halo = Image.new("RGBA", (BASE, BASE)); hp = halo.load(); g = glyphs.load()
    for y in range(BASE):
        for x in range(BASE):
            if g[x, y][3] == 0 and any(0 <= x + dx < BASE and 0 <= y + dy < BASE and g[x + dx, y + dy][3]
                                       for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                hp[x, y] = MANA + (90,)
    icon.alpha_composite(halo); icon.alpha_composite(glyphs)
    # The orb itself, from the table's art, in the middle
    orb = Image.open("assets/art32_selected/machines/infusionTable.png").convert("RGBA").crop(ORB_BOX)
    op = orb.load()
    for y in range(orb.height):                 # Only the orb, not the stand under it
        for x in range(orb.width):
            r, g_, b, a = op[x, y]
            if (x - 5.5) ** 2 + (y - 5.5) ** 2 > 5.6 ** 2 or (r > b and a):     # Outside the orb, or the brown stand
                op[x, y] = (0, 0, 0, 0)
    icon.alpha_composite(orb, (BASE // 2 - 6, BASE // 2 - 6))
    return icon


icon = make()
big = icon.resize((256, 256), Image.NEAREST)
icon.resize((128, 128), Image.NEAREST).save("assets/icon.png")
big.save("tools/build/icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("Wrote assets/icon.png and tools/build/icon.ico")
