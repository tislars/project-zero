"""Draw the app icon in the style of the map: the project icon and the layers of Android's adaptive icon. All our own."""

import math
from pathlib import Path

from PIL import Image, ImageDraw

import build_unit_art as art

ICON_DIR = Path(__file__).resolve().parent.parent / "game" / "icon"
FULL = 432  # an adaptive layer is 108 dp, of which a launcher shows at most the middle 72 and always the circle of 66
SEEN = 288
SAFE = 264
SMOOTH = 4

GREY = (95, 101, 92)  # the countries' colours on the map, from data/countries.yaml
RED = (181, 71, 60)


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


def layers():
    """The foreground and background. A staff map: an attack arrow over the border, to the star of the next country's capital."""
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


def build():
    """File name -> image."""
    foreground, background = layers()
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


if __name__ == "__main__":
    ICON_DIR.mkdir(exist_ok=True)
    for name, image in build().items():
        image.save(ICON_DIR / name, optimize=True)
