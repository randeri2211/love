"""Wand and staff parts from a theme(see artgen.py, the same model and theme files)

Every part on the parts sheet(assets/art32/tools.png, made by tools/partart) is redrawn on its own: the part scaled up
with hard pixels on plain grey is the start(img2img) and the theme prompt says what it is. Then it is shrunk back, cut
out of the grey(its shape is the model's, the part stays in its spot so its sockets stay close), every part put on one
palette so they look like a set, and given a dark outline so it reads small
The result is tools.png in assets/art32_<theme>(next to that theme's blocks, made if there are none yet)

    python sprites.py themes/storybook_twilight_a.json                   make the ones not made yet
    python sprites.py themes/storybook_twilight_a.json --only OakRod     make these again
    python sprites.py themes/storybook_twilight_a.json --post            only redo the palette and the sheet
    python sprites.py themes/storybook_twilight_a.json --denoise 0.8     how far from the placeholder it may go
    python sprites.py themes/storybook_twilight_a.json --regen --seed 7  all of them again, another try

Run it with ComfyUI's own Python: D:/ComfyUI/ComfyUI_windows_portable/python_embeded/python.exe
"""
import argparse
import json
import os
import shutil
import sys
import time

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from artgen import BACKGROUND, GAME, HERE, Comfy, graph, shrink

SCALE = 8       # Model pixels a sprite pixel: the pixel art LoRA draws its pixels about 8 wide
MIN_SIZE = 512  # The smallest image the model is given, a small part sits in the middle of grey
PAD = 3         # Sprite pixels of grey around a part, room for the model to round its shape
LAYOUT = os.path.join(GAME, "tools", "partart", "layout.txt")
SHEET = os.path.join(GAME, "assets", "art32", "tools.png")

# What every part is, by its kind and its look(see animations/toolSprites.lua). A part alone means little to the model,
# so every one says what it belongs to and where on it it goes; {material} is its look
# How a wand rod's head holds its gem, by its style(see ToolSprites.RODS); "tendrils" wording says wood, the material
# words still decide what it is made of
HEADS = {
    "tendrils": "at the right end the stick splits into twisting tendrils that curl around and hold a magic gem, like "
                "roots gripping a stone",
    "prongs": "a scepter, the shaft ends in a metal crown of pointed prongs at the right end that grip a magic gem at "
              "its very tip",
    "ring": "near the right end a ring mount that holds a magic gem",
    "set": "an oval setting partway along the shaft with a magic gem sunk flush into it, the shaft carrying on to a "
           "tapered point on the right",
}
KINDS = {
    "rod": "a complete magical wizard wand made of {material}, lying on its side, a carved handle with a pommel on the "
           "left, {head}, one single cohesive object",
    "largeRod": "a complete magical wizard staff made of {material}, lying on its side, the foot on the left, near the "
                "right end a cage of two curved prongs that holds two magic gems, one single cohesive object",
    "core": "one single small round magic gem core, {material}, a bright highlight and a dark rim, detailed, close "
            "up, alone, nothing else, no handle, no stick, centered",
    "focus": "one single floating magic focus crystal, {material}, a faceted gem pointed at the top and bottom, glowing "
             "softly, close up, alone, nothing else, no stand, no hand, centered",
    "tome": "one single open magic spellbook seen from the front, {material} cover under two curved cream pages with "
            "lines of runic writing, the pages fanning up from the spine in the middle, close up, alone, nothing else, "
            "no hands, centered",
    "tomeClosed": "one single closed magic spellbook seen from the front, {material} cover, the spine on the left, "
                  "cream page edges on the right, an emblem on the cover, close up, alone, nothing else, centered",
    "shield": "one single heater shield seen from the front, {material}, a flat top curving down to a point, a rim "
              "and a round boss in the middle, close up, alone, nothing else, no arm, centered",
    "mote": "one single tiny glowing magic spark of {material}, a small floating four pointed star of light with a "
            "bright white heart and a soft glow, close up, alone, nothing else, no handle, no stick, centered",
}
# Motes are sparks, not lumps of their material: what each one is made of when it is a mote
MOTE_LOOKS = {
    "wood": "a warm green and amber nature spirit, a seed of light with one tiny leaf",
    "copper": "a hot orange copper ember",
    "iron": "a cold silver white steel shard",
    "gold": "a bright golden star",
}

# Cores are where a tool's magic is: what each one looks like as a core, with detail that reads when small
CORE_LOOKS = {
    "plain": "a faceted light grey crystal",
    "wood": "a polished wooden orb carved with a glowing green rune",
    "copper": "a faceted orange copper gem with a warm glow inside",
    "iron": "a dark steel orb engraved with glowing pale blue runes",
    "gold": "a golden orb set with a faceted blue sapphire",
    "slime": "a translucent green slime orb with bubbles and a glowing heart",
}

LOOKS = {
    "plain": "plain light grey untextured material",
    "oak": "gnarled oak wood with bark grain and knots",
    "pine": "smooth straight pale pine wood with a leather wrapped grip and a bright polished silver steel crown",
    "cactus": "a green segmented cactus with small pale spines",
    "horn": "a pearly white spiral unicorn horn with a soft shine",
    "wood": "carved warm brown wood with clear carved grooves",
    "copper": "bright polished orange copper with a warm shine",
    "iron": "polished steel grey iron, smooth and shiny",
    "gold": "polished gold set with a small blue gem",
    "slime": "translucent glossy green slime",
    # Off hand items: focus crystals and tome covers(shields use wood, copper and iron above)
    "ember": "a fiery orange and red ember crystal with a flame flickering at its tip",
    "lancer": "a tall narrow mint green prism crystal, sharp like a lance",
    "arcane": "a deep blue arcane crystal with a glowing white rune inside",
    "siphon": "a dark violet crystal with a swirling purple vortex inside",
    "warding": "pale blue leather with silver ward runes and silver corners",
    "arcaneTome": "deep violet leather with glowing lilac arcane symbols and gold corners",
}
# Kinds drawn as one whole object(the off hand items): cut out where the placeholder was and in its outline(see
# in_place), the model keeps them where they were. Finding them against the grey would lose a grey shield or focus
WHOLE = ("focus", "tome", "tomeClosed", "shield")


def layout():
    # Every sprite on the sheet: name, x, y, w, h, kind, look, style(written by tools/partart)
    out = []
    for line in open(LAYOUT, encoding="utf-8"):
        name, x, y, w, h, kind, look, style = line.split()
        out.append((name, int(x), int(y), int(w), int(h), kind, look, style))
    return out


def outline(sprite):
    # Every shown pixel next to a clear one gets a dark shade of its own color, so the part reads at game size
    w, h = sprite.size
    px = sprite.load()
    shown = [[px[x, y][3] > 0 for y in range(h)] for x in range(w)]
    out = sprite.copy()
    opx = out.load()
    for x in range(w):
        for y in range(h):
            if not shown[x][y]:
                continue
            edge = any(not (0 <= x + dx < w and 0 <= y + dy < h and shown[x + dx][y + dy])
                       for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge:
                r, g, b, a = px[x, y]
                opx[x, y] = (r * 2 // 5, g * 2 // 5, b * 2 // 5, 255)
    return out


def start_image(sheet, x, y, sw, sh):
    # One part scaled up with hard pixels in the middle of a plain grey square of at least MIN_SIZE(the model draws
    # poorly smaller), the sides multiples of 16. Returns the image and where the part is on it
    part = sheet.crop((x, y, x + sw, y + sh))
    pw, ph = sw * SCALE, sh * SCALE
    w = max(MIN_SIZE, -(-(pw + 2 * PAD * SCALE) // 16) * 16)
    h = max(MIN_SIZE, -(-(ph + 2 * PAD * SCALE) // 16) * 16)
    # The part on the sprite grid, so it shrinks back onto whole pixels
    px, py = (w - pw) // 2 // SCALE * SCALE, (h - ph) // 2 // SCALE * SCALE
    flat = Image.new("RGB", (w, h), BACKGROUND)
    flat.paste(part.resize((pw, ph), Image.NEAREST), (px, py), part.resize((pw, ph), Image.NEAREST).getchannel("A"))
    return flat, (px // SCALE, py // SCALE)


def biggest_blob(mask):
    # The box around the biggest piece of a mask(touching pixels), found on a small copy of it, in the mask's pixels
    step = 4
    small = mask.resize((mask.width // step, mask.height // step), Image.BOX)
    w, h = small.size
    on = [a >= 128 for a in small.getdata()]
    seen = [False] * (w * h)
    best, best_box = 0, None
    for start in range(w * h):
        if not on[start] or seen[start]:
            continue
        seen[start] = True
        todo, count = [start], 0
        x0, y0, x1, y1 = w, h, 0, 0
        while todo:
            i = todo.pop()
            count += 1
            x, y = i % w, i // w
            x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
            for j in (i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w, i + w):
                if 0 <= j < w * h and on[j] and not seen[j]:
                    seen[j] = True
                    todo.append(j)
        if count > best:
            best, best_box = count, (x0 * step, y0 * step, (x1 + 1) * step, (y1 + 1) * step)
    return best_box


def fit(raw, sw, sh, speckless=False):
    # The drawn part stretched to fill its cell(sw x sh sprite pixels), so a rod is as long as its sockets need however
    # long the model drew it: the box around what isnt the grey, shrunk to sprite pixels(see artgen.shrink), with the
    # shape the drawing covers. Returns the part and its shape
    # speckless leaves out stray specks around a small drawing(a mote, a core), they would stretch the box and shrink the
    # part to a dot. Not for rods, a thin rod would go with them
    w, h = raw.size
    corners = [raw.getpixel(p) for p in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1))]
    back = tuple(sum(c[k] for c in corners) // 4 for k in range(3))
    mask = Image.new("L", raw.size)
    # Further from the grey for a mote, the grey behind a tiny drawing is never quite even
    near = 90 if speckless else 40
    mask.putdata([0 if sum(abs(p[k] - back[k]) for k in range(3)) < near else 255 for p in raw.getdata()])
    box = mask.getbbox() or (0, 0, w, h)
    if speckless:
        # The biggest piece of the drawing(the specks are left out), then a square around it with a little room, so
        # the part keeps its shape
        body = biggest_blob(mask)
        if body is not None:
            cx, cy = (body[0] + body[2]) / 2, (body[1] + body[3]) / 2
            half = max(body[2] - body[0], body[3] - body[1]) * 0.55
            box = (int(cx - half), int(cy - half), int(cx + half), int(cy + half))
    big = (sw * SCALE, sh * SCALE)
    part = shrink(raw.crop(box).resize(big, Image.LANCZOS), SCALE)
    # A pixel is part of the shape when the drawing covers enough of it, less for a mote, whose thin points would go
    cover = 60 if speckless else 110
    shape = mask.crop(box).resize((sw, sh), Image.BOX).point(lambda a: 255 if a >= cover else 0)
    return part, shape


def in_place(raw, spot, sw, sh):
    # The drawing where the placeholder was on the start image(spot, in sprite pixels), shrunk to sprite pixels
    x, y = spot[0] * SCALE, spot[1] * SCALE
    return shrink(raw.crop((x, y, x + sw * SCALE, y + sh * SCALE)), SCALE)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("theme", help="a theme file(see themes/example.json)")
    parser.add_argument("--only", help="comma separated part names to make again, the others are kept")
    parser.add_argument("--regen", action="store_true", help="make every part again")
    parser.add_argument("--post", action="store_true", help="dont generate, only redo the palette and the sheet")
    parser.add_argument("--denoise", type=float, help="how far from the placeholder(the theme's sprite_denoise, 0.8)")
    parser.add_argument("--seed", type=int, help="the theme's seed by default")
    parser.add_argument("--server", default="http://127.0.0.1:8188", help="where ComfyUI runs")
    args = parser.parse_args()

    theme = json.load(open(args.theme, encoding="utf-8"))
    theme["denoise"] = args.denoise or theme.get("sprite_denoise", 0.8)
    seed = args.seed if args.seed is not None else theme["seed"]
    work = os.path.join(HERE, "out", theme["name"] + "_tools")
    raw_dir = os.path.join(work, "raw")
    os.makedirs(raw_dir, exist_ok=True)

    sheet = Image.open(SHEET).convert("RGBA")
    sprites = layout()
    only = set(args.only.split(",")) if args.only else None

    if not args.post:
        comfy = Comfy(args.server)
        for i, (name, x, y, sw, sh, kind, look, style) in enumerate(sprites):
            path = os.path.join(raw_dir, name + ".png")
            if (only and name not in only) or (os.path.exists(path) and not args.regen and not only):
                continue
            start, spot = start_image(sheet, x, y, sw, sh)
            material = {"mote": MOTE_LOOKS, "core": CORE_LOOKS}.get(kind, {}).get(look, LOOKS[look])
            subject = KINDS[kind].replace("{material}", material).replace("{head}", HEADS.get(style, ""))
            prompt = theme["prompt"].replace("{subject}", subject)
            prompt += ", single object on a plain grey background, side view, crisp clean pixel art, no shadow"
            upload = comfy.upload(start, f"artgen_{theme['name']}_tool_{name}.png")
            started = time.time()
            image = comfy.run(graph(theme, upload, prompt, seed + i, None, False, None, start.size))
            image.save(path)
            json.dump({"spot": spot}, open(os.path.join(raw_dir, name + ".json"), "w"))
            print(f"{name:22s} {time.time() - started:5.1f} s", flush=True)

    # Every part made so far: shrunk back to sprite pixels, cut out of its grey, onto one palette for the set
    made, shapes = {}, {}
    for name, x, y, sw, sh, kind, look, style in sprites:
        path = os.path.join(raw_dir, name + ".png")
        if not os.path.exists(path):
            continue
        raw = Image.open(path).convert("RGB")
        current = sheet.crop((x, y, x + sw, y + sh)).getchannel("A").point(lambda a: 255 if a >= 128 else 0)
        if kind in WHOLE:
            spot = json.load(open(os.path.join(raw_dir, name + ".json")))["spot"]
            made[name], shapes[name] = in_place(raw, spot, sw, sh), current
            continue
        small, shape = fit(raw, sw, sh, kind in ("mote", "core"))
        made[name] = small
        # Where the model drew almost nothing the placeholder's shape is kept, so a part never goes missing
        enough = sum(1 for a in shape.getdata() if a) >= sum(1 for a in current.getdata() if a) // 3
        enough = enough or (kind in ("mote", "core") and shape.getbbox() is not None)     # A thin spark is still a mote
        shapes[name] = shape if enough else current
    if not made:
        sys.exit("Nothing made yet")
    shown = []
    for name, small in made.items():
        shown += [p for p, a in zip(small.getdata(), shapes[name].getdata()) if a]
    strip = Image.new("RGB", (len(shown), 1))
    strip.putdata(shown)
    palette = strip.quantize(colors=theme.get("sprite_palette_colors", 40), method=Image.Quantize.MAXCOVERAGE,
                             dither=Image.Dither.NONE)

    out = sheet.copy()
    for name, x, y, sw, sh, kind, look, style in sprites:
        if name not in made:
            continue
        part = made[name].quantize(palette=palette, dither=Image.Dither.NONE).convert("RGBA")
        part.putalpha(shapes[name])
        out.paste(Image.new("RGBA", (sw, sh)), (x, y))
        out.paste(outline(part), (x, y))

    folder = os.path.join(GAME, "assets", "art32_" + theme["name"])
    if not os.path.exists(folder):
        shutil.copytree(os.path.join(GAME, "assets", "art32"), folder)
    out.save(os.path.join(folder, "tools.png"))
    # Before beside after, six times bigger
    k = 6
    preview = Image.new("RGBA", (sheet.size[0] * k * 2 + 24, sheet.size[1] * k), (40, 36, 58, 255))
    preview.alpha_composite(sheet.resize((sheet.size[0] * k, sheet.size[1] * k), Image.NEAREST), (0, 0))
    preview.alpha_composite(out.resize((sheet.size[0] * k, sheet.size[1] * k), Image.NEAREST), (sheet.size[0] * k + 24, 0))
    preview.save(os.path.join(work, "preview.png"))
    print(f"{len(made)} parts into {os.path.join(folder, 'tools.png')}, before and after in "
          f"{os.path.join(work, 'preview.png')}")


if __name__ == "__main__":
    main()
