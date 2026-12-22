"""Draw the app icon in the style of the map and its units: the project icon and the layers of Android's adaptive icon.

DESIGNS holds the candidates and DESIGN the one the game ships. Everything is our own drawing.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw

import build_unit_art as art

DESIGN = "A"
ROOT = Path(__file__).resolve().parent.parent
ICON_DIR = ROOT / "game" / "icon"
SHEET_PNG = ROOT / "out" / "icons.png"
FULL = 432  # an adaptive layer is 108 dp, of which a launcher shows at most the middle 72 and always the circle of 66
SEEN = 288
SAFE = 264
SMOOTH = 4
OUTLINE_DIRECTIONS = 64

GREY = (95, 101, 92)  # the countries' colours on the map, from data/countries.yaml
RED = (181, 71, 60)
ORANGE = (224, 120, 46)
BLUE = (63, 109, 176)
YELLOW = (216, 183, 67)


class Layer:
    """A square layer in units of FULL, drawn larger and scaled down."""

    def __init__(self, colour=(0, 0, 0, 0)):
        self.image = Image.new("RGBA", (FULL * SMOOTH, FULL * SMOOTH), colour)
        self.draw = ImageDraw.Draw(self.image)

    def poly(self, colour, points):
        self.draw.polygon([(x * SMOOTH, y * SMOOTH) for x, y in points], fill=colour)

    def line(self, colour, width, points):
        self.draw.line([(x * SMOOTH, y * SMOOTH) for x, y in points], fill=colour, width=width * SMOOTH, joint="curve")

    def disc(self, colour, x, y, r):
        self.draw.ellipse([(v - r) * SMOOTH for v in (x, y)] + [(v + r) * SMOOTH for v in (x, y)], fill=colour)

    def done(self):
        return self.image.resize((FULL, FULL), Image.Resampling.LANCZOS)


def _border(start, end, sway):
    """A country border from start to end that wanders like one on the map."""
    length = math.dist(start, end)
    dx, dy = (end[0] - start[0]) / length, (end[1] - start[1]) / length
    points = []
    for i in range(121):
        t = i / 120
        off = sway * (0.6 * math.sin(t * 9.5 + 0.7) + 0.3 * math.sin(t * 23 + 2) + 0.14 * math.sin(t * 57))
        points.append((start[0] + dx * length * t - dy * off, start[1] + dy * length * t + dx * off))
    return points


def _two_countries(left, right, start, end, sway):
    """The land left of a border that runs from top to bottom, and the land right of it."""
    layer = Layer(right + (255,))
    border = _border(start, end, sway)
    layer.poly(left, [(0, 0), *border, (0, FULL)])
    layer.line(art.INK, 9, border)
    return layer.done()


def _placed(figure, scale, x, y):
    """An outlined unit drawing with its cell's corner at (x, y), at `scale` pixels per cell unit."""
    image = Image.new("RGBA", (FULL, FULL))
    size = (round(art.CELL[0] * scale), round(art.CELL[1] * scale))
    image.alpha_composite(figure.resize(size, Image.Resampling.LANCZOS), (round(x), round(y)))
    return image


def soldier():
    """The helmeted soldier of the counters, looking across a border."""
    pen = art.Pen()
    pen.poly(art.CLOTH, (7, 52), (10, 43), (23, 36), (41, 36), (54, 43), (57, 52))
    pen.poly(art.CLOTH_LIGHT, (26, 36), (39, 36), (34, 46))
    pen.limb(art.STRAP, 3.4, (18, 39), (23, 51))
    pen.limb(art.STRAP, 3.4, (46, 39), (42, 51))
    art._head(pen, 31, 22, 2.5)
    return _placed(pen.outlined(OUTLINE_DIRECTIONS), 5.5, 216 - 31.4 * 5.5, 110), _two_countries(ORANGE, BLUE, (262, 0), (190, FULL), 34)


def tank():
    """A tank rolling over a border: the counters' tank with fewer and larger parts."""
    pen = art.Pen()
    pen.limb(art.STEEL, 4.4, (38, 20), (58, 18.6))
    pen.limb(art.STEEL, 6.4, (55, 18.8), (58, 18.6))
    pen.poly(art.HULL_DARK, (18, 13), (21, 8), (31, 8), (34, 13))
    pen.poly(art.HULL, (11, 28), (13, 16), (18, 12), (35, 12), (43, 20), (44, 28))
    pen.poly(art.HULL_LIGHT, (12.6, 17), (18, 12), (35, 12), (39, 16.4))
    pen.poly(art.HULL, (3, 36), (6, 27), (49, 27), (60, 34), (60, 38))
    pen.poly(art.HULL_LIGHT, (5.2, 29.6), (6, 27), (49, 27), (53, 29.6))
    pen.poly(art.TRACK, (3, 39), (7, 34), (56, 34), (61, 39), (60, 44), (52, 51), (12, 51), (4, 44))
    for x in (13.6, 32, 50.4):
        pen.oval(art.INK, x, 42.4, 7.6)
        pen.oval(art.WHEEL, x, 42.4, 6)
        pen.oval(art.INK, x, 42.4, 2)
    return _placed(pen.outlined(OUTLINE_DIRECTIONS), 3.75, 216 - 32 * 3.75, 216 - 29.6 * 3.75), _two_countries(YELLOW, RED, (250, 0), (176, FULL), 34)


def arrow():
    """A staff map: an attack arrow over the border, to the star of the next country's capital."""
    layer = Layer()
    curve = [(118 + 114 * t + 14 * t * t, 306 - 150 * t * t - 6 * t) for t in (i / 40 for i in range(41))]
    end, before = curve[-1], curve[-6]
    length = math.dist(before, end)
    ux, uy = (end[0] - before[0]) / length, (end[1] - before[1]) / length

    def shape(grow):
        sides = ([], [])
        for i, (x, y) in enumerate(curve[:-1]):
            nx, ny = curve[i + 1]
            step = math.dist((x, y), (nx, ny))
            half = 15 + 13 * i / 40 + grow
            for side, sign in zip(sides, (1, -1)):
                side.append((x - (ny - y) / step * half * sign, y + (nx - x) / step * half * sign))
        head = 62 + 2.2 * grow
        tip = (end[0] + ux * (58 + 2.2 * grow), end[1] + uy * (58 + 2.2 * grow))
        base = (end[0] - ux * (12 + grow), end[1] - uy * (12 + grow))
        wings = [(base[0] - uy * head * s, base[1] + ux * head * s) for s in (1, -1)]
        start = (curve[0][0] - 0.5 * grow, curve[0][1])
        points = [start, *sides[0], wings[0], tip, wings[1], *reversed(sides[1])]
        return [(140 + (x - 118) * 0.6, 298 + (y - 306) * 0.6) for x, y in points]

    layer.poly(art.INK, shape(10))
    layer.poly(art.PAPER, shape(0))
    x, y = 258, 130
    layer.disc(art.INK, x, y, 33)
    layer.disc(art.PAPER, x, y, 27)
    layer.poly(art.INK, [
        (x + math.sin(math.pi * i / 5) * r, y - math.cos(math.pi * i / 5) * r) for i, r in enumerate([22, 9] * 5)
    ])
    return layer.done(), _two_countries(GREY, RED, (96, 0), (300, FULL), 40)


DESIGNS = {"A": soldier, "B": tank, "C": arrow}


def build(design=DESIGN):
    """File name -> image."""
    foreground, background = DESIGNS[design]()
    edge = (FULL - SEEN) // 2
    whole = Image.alpha_composite(background, foreground).crop((edge, edge, FULL - edge, FULL - edge)).resize((512, 512), Image.Resampling.LANCZOS)
    icon = Image.new("RGBA", whole.size)
    icon.paste(whole, mask=_mask(512, 96))
    # Themed icons use the shape alone: the light parts of the drawing, with its ink lines left open.
    shape = Image.new("RGBA", (FULL, FULL), (255, 255, 255, 0))
    light = foreground.convert("L").point(lambda v: min(255, max(0, round((v - 25) * 2.2))))
    shape.putalpha(Image.composite(light, Image.new("L", light.size), foreground.getchannel("A")))
    return {
        "icon.png": icon,
        "launcher.png": icon.resize((192, 192), Image.Resampling.LANCZOS),
        "foreground.png": foreground,
        "background.png": background.convert("RGB"),
        "monochrome.png": shape,
    }


def _mask(size, radius):
    big = Image.new("L", (size * 4, size * 4))
    ImageDraw.Draw(big).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius * 4, fill=255)
    return big.resize((size, size), Image.Resampling.LANCZOS)


def sheet():
    """The designs side by side: large, and at 96 and 48 pixels in both common masks on light and dark."""
    image = Image.new("RGB", (1200, 330 * len(DESIGNS)), (128, 128, 128))
    draw = ImageDraw.Draw(image)
    edge = (FULL - SEEN) // 2
    for row, design in enumerate(DESIGNS):
        top = row * 330
        foreground, background = DESIGNS[design]()
        whole = Image.alpha_composite(background, foreground).crop((edge, edge, FULL - edge, FULL - edge))
        draw.text((14, top + 6), design, fill=(255, 255, 255), font_size=40)
        image.paste(whole, (60, top + 21), _mask(SEEN, 64))
        for column, ground in enumerate(((244, 244, 244), (24, 26, 30))):
            left = 380 + column * 310
            draw.rectangle([left, top + 10, left + 300, top + 320], fill=ground)
            for line, round_share in enumerate((0.5, 0.22)):
                for x, size in ((30, 96), (170, 48), (240, 36)):
                    small = whole.resize((size, size), Image.Resampling.LANCZOS)
                    image.paste(small, (left + x, top + 40 + line * 140 + (96 - size) // 2), _mask(size, round(size * round_share)))
        mono = build(design)["monochrome.png"].crop((edge, edge, FULL - edge, FULL - edge)).resize((144, 144), Image.Resampling.LANCZOS)
        image.paste((60, 72, 96), (1010, top + 90, 1154, top + 234), _mask(144, 72))
        image.paste((206, 220, 250), (1010, top + 90, 1154, top + 234), mono.getchannel("A"))
    return image


if __name__ == "__main__":
    ICON_DIR.mkdir(exist_ok=True)
    for name, image in build().items():
        image.save(ICON_DIR / name, optimize=True)
    SHEET_PNG.parent.mkdir(exist_ok=True)
    sheet().save(SHEET_PNG)
