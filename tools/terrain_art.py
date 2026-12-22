"""Terrain symbols for the map: our own pen-and-wash drawings in an atlas, and where each one stands."""

import math

import numpy as np
from PIL import Image, ImageDraw

CELL = 128  # atlas pixels per symbol
VARIANTS = 4  # drawings per terrain, one atlas column each
SUPERSAMPLE = 4
INK = (62, 44, 28, 215)
LIGHT = (255, 246, 222, 150)
# Terrain -> atlas row (in this order) and spread: symbol size, and the least distance between two feet across and
# down, in map pixels. Rows closer than the size overlap, the southern symbol in front.
SYMBOLS = {
    "plains": {"size": 18, "spacing": (28, 20)},
    "forest": {"size": 20, "spacing": (13, 10)},
    "hills": {"size": 25, "spacing": (25, 14)},
    "mountains": {"size": 31, "spacing": (22, 15)},
    "city": {"size": 23, "spacing": (20, 14)},
}
TRIES = 700  # spots tried per province
BORDER_GAP = 4  # map pixels kept free inside a province's edge, so the border lines stay clear
HOUSES = 14  # groups of houses per city province, as close to the city as they fit


class Pen:
    """Draws one symbol in coordinates from 0 to 1 with a slightly unsteady hand."""

    def __init__(self, rng: np.random.Generator):
        self.rng = rng
        self.scale = CELL * SUPERSAMPLE
        self.image = Image.new("RGBA", (self.scale, self.scale))
        self.draw = ImageDraw.Draw(self.image)

    def _wobble(self, points: list, amount: float) -> list:
        """The path in short steps, each nudged a little off the line."""
        path = []
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            steps = max(1, int(math.hypot(x1 - x0, y1 - y0) / 0.05))
            for i in range(steps):
                t = i / steps
                nudge = self.rng.normal(0, amount, 2) if path else (0, 0)
                path.append((x0 + (x1 - x0) * t + nudge[0], y0 + (y1 - y0) * t + nudge[1]))
        path.append(points[-1])
        return [(x * self.scale, y * self.scale) for x, y in path]

    def line(self, points: list, width: float = 0.022, colour: tuple = INK, wobble: float = 0.004) -> None:
        path = self._wobble(points, wobble)
        self.draw.line(path, fill=colour, width=round(width * self.scale), joint="curve")
        r = width * self.scale / 2
        for x, y in (path[0], path[-1]):
            self.draw.ellipse((x - r, y - r, x + r, y + r), fill=colour)

    def shape(self, points: list, fill: tuple, width: float = 0.022, wobble: float = 0.004) -> None:
        closed = points + [points[0]]
        path = self._wobble(closed, wobble)
        self.draw.polygon(path, fill=fill)
        if width:
            self.draw.line(path + path[:2], fill=INK, width=round(width * self.scale), joint="curve")

    def result(self) -> Image.Image:
        return self.image.resize((CELL, CELL), Image.LANCZOS)


def _arc(cx: float, cy: float, rx: float, ry: float, start: float, end: float, steps: int = 24) -> list:
    """Points along an ellipse, in degrees clockwise from the right."""
    angles = np.radians(np.linspace(start, end, steps))
    return [(cx + rx * math.cos(a), cy + ry * math.sin(a)) for a in angles]


def _plains(pen: Pen, variant: int) -> None:
    """Ploughed fields and tufts of grass."""
    if variant < 2:
        lean = 0.14 if variant else -0.14
        for i in range(5):
            y = 0.5 + i * 0.09
            pen.line([(0.2 - lean * (i / 4 - 0.5), y), (0.8 - lean * (i / 4 - 0.5), y)], 0.024, (*INK[:3], 165))
        return
    for x, y in ((0.3, 0.86), (0.68, 0.7)) if variant == 2 else ((0.5, 0.86),):
        for dx, height in ((-0.11, 0.13), (-0.04, 0.2), (0.04, 0.21), (0.11, 0.12)):
            pen.line([(x + dx * 0.4, y), (x + dx, y - height)], 0.024, (*INK[:3], 185))


def _forest(pen: Pen, variant: int) -> None:
    if variant % 2 == 0:
        height = 0.76 if variant else 0.68
        pen.line([(0.5, 0.92), (0.5, 0.75)], 0.05)
        for i, half in enumerate((0.27, 0.21, 0.14)):  # tiers of a spruce, bottom first
            base = 0.82 - i * height * 0.26
            pen.shape([(0.5 - half, base), (0.5, base - height * 0.42), (0.5 + half, base)], (52, 92, 52, 190))
            pen.line([(0.5 + half * 0.35, base - 0.05), (0.5 + half * 0.6, base - 0.04)], 0.03, (30, 56, 34, 200))
        return
    pen.line([(0.5, 0.92), (0.5, 0.66)], 0.055)
    r = 0.27 if variant == 1 else 0.24
    crown = []
    lobes = 7
    for i in range(lobes):  # the scalloped crown of a broad-leaved tree
        a = 360 / lobes * i
        cx, cy = 0.5 + r * 0.72 * math.cos(math.radians(a)), 0.45 + r * 0.72 * math.sin(math.radians(a))
        crown += _arc(cx, cy, r * 0.5, r * 0.5, a - 75, a + 75, 8)
    pen.shape(crown, (82, 116, 58, 190), wobble=0.002)
    pen.line(_arc(0.5, 0.45, r * 0.7, r * 0.7, 10, 80, 8), 0.035, (44, 70, 36, 190))


def _hills(pen: Pen, variant: int) -> None:
    def hill(cx: float, rx: float, ry: float) -> None:
        pen.shape(_arc(cx, 0.88, rx, ry, 180, 360), (140, 104, 60, 95), width=0)
        pen.line(_arc(cx, 0.88, rx, ry, 180, 360), 0.024)
        for i in range(4):  # hatching down the eastern slope
            a = math.radians(-62 + i * 14)
            x, y = cx + rx * math.cos(a), 0.88 + ry * math.sin(a)
            pen.line([(x - 0.012, y + 0.05), (x - 0.045, min(0.87, y + 0.17))], 0.017, (*INK[:3], 170))

    if variant in (0, 2):
        hill(0.68, 0.24, 0.24 + variant * 0.03)
        hill(0.37, 0.29, 0.33 - variant * 0.04)
    else:
        hill(0.5, 0.41, 0.28 + variant * 0.03)


def _mountains(pen: Pen, variant: int) -> None:
    def peak(cx: float, top: float, half: float) -> None:
        base = 0.92
        height = base - top
        left, right = (cx - half, base), (cx + half, base)
        ridge = [(cx, top), (cx + half * 0.1, top + height * 0.25), (cx - half * 0.08, top + height * 0.5), (cx + half * 0.12, base)]
        pen.shape([left, (cx, top), *ridge[1:]], LIGHT, width=0)
        pen.shape([*ridge, right], (92, 82, 78, 190), width=0)
        pen.line([left, (cx - half * 0.45, top + height * 0.5), (cx, top), (cx + half * 0.5, top + height * 0.46), right], 0.026, wobble=0.007)
        pen.line(ridge, 0.016, wobble=0.006)
        for i in range(3):
            y = top + height * (0.36 + i * 0.2)
            x = cx + half * (0.36 + i * 0.2) * 0.62
            pen.line([(x, y), (x + half * 0.1, y + height * 0.16)], 0.015)

    if variant == 0:
        peak(0.5, 0.14, 0.4)
    elif variant == 1:
        peak(0.68, 0.36, 0.24)
        peak(0.4, 0.16, 0.32)
    elif variant == 2:
        peak(0.32, 0.4, 0.24)
        peak(0.6, 0.2, 0.32)
    else:
        peak(0.48, 0.26, 0.4)


def _city(pen: Pen, variant: int) -> None:
    wall, roof, side = (236, 222, 192, 235), (150, 66, 48, 235), (176, 156, 126, 235)

    def house(x: float, base: float, w: float, h: float) -> None:
        depth = w * 0.45
        rise = 0.12
        pen.shape([(x + w, base), (x + w, base - h), (x + w + depth, base - h), (x + w + depth, base)], side, 0.018, 0.002)
        pen.shape([(x + w / 2, base - h - rise), (x + w, base - h), (x + w + depth, base - h), (x + w / 2 + depth, base - h - rise)], roof, 0.018, 0.002)
        pen.shape([(x, base), (x, base - h), (x + w / 2, base - h - rise), (x + w, base - h), (x + w, base)], wall, 0.018, 0.002)
        pen.line([(x + w * 0.5, base - h * 0.35), (x + w * 0.5, base - h * 0.6)], 0.035, wobble=0)

    if variant == 0:
        house(0.42, 0.62, 0.22, 0.2)
        house(0.1, 0.78, 0.22, 0.2)
        house(0.5, 0.9, 0.24, 0.18)
    elif variant == 1:  # a church between the houses
        house(0.56, 0.72, 0.22, 0.2)
        pen.shape([(0.32, 0.74), (0.32, 0.36), (0.48, 0.36), (0.48, 0.74)], wall, 0.018, 0.002)
        pen.shape([(0.3, 0.37), (0.4, 0.1), (0.5, 0.37)], (84, 92, 100, 235), 0.018, 0.002)
        house(0.12, 0.9, 0.24, 0.18)
        house(0.52, 0.92, 0.2, 0.14)
    elif variant == 2:  # blocks of flats
        for x, base, h in ((0.46, 0.68, 0.42), (0.12, 0.84, 0.46), (0.54, 0.92, 0.32)):
            pen.shape([(x + 0.22, base), (x + 0.22, base - h), (x + 0.32, base - h - 0.06), (x + 0.32, base - 0.06)], side, 0.018, 0.002)
            pen.shape([(x, base - h), (x + 0.1, base - h - 0.06), (x + 0.32, base - h - 0.06), (x + 0.22, base - h)], roof, 0.018, 0.002)
            pen.shape([(x, base), (x, base - h), (x + 0.22, base - h), (x + 0.22, base)], wall, 0.018, 0.002)
            for row in range(int(h / 0.11)):
                for column in (0.06, 0.15):
                    pen.line([(x + column, base - h + 0.07 + row * 0.11), (x + column + 0.02, base - h + 0.07 + row * 0.11)], 0.032, wobble=0)
    else:
        house(0.14, 0.66, 0.24, 0.18)
        house(0.46, 0.84, 0.26, 0.24)


DRAW = {"plains": _plains, "forest": _forest, "hills": _hills, "mountains": _mountains, "city": _city}


def atlas() -> Image.Image:
    """One row per terrain, one column per variant."""
    sheet = Image.new("RGBA", (CELL * VARIANTS, CELL * len(SYMBOLS)))
    for row, kind in enumerate(SYMBOLS):
        for variant in range(VARIANTS):
            pen = Pen(np.random.default_rng([row, variant]))
            DRAW[kind](pen, variant)
            sheet.paste(pen.result(), (variant * CELL, row * CELL))
    return sheet


def place(ids: np.ndarray, records: list) -> list:
    """Every symbol as [atlas cell, x of its middle, y of its foot, size] in map pixels, north to south. A symbol
    stands wholly inside its province, so it never runs through a border."""
    placed = []
    sheet = atlas()
    drawn = [_cell(sheet, i).getbbox() for i in range(len(SYMBOLS) * VARIANTS)]
    lines, columns = np.nonzero(ids)
    boxes = np.full((int(ids.max()) + 1, 4), (ids.shape[1], ids.shape[0], 0, 0))
    found = ids[lines, columns]
    np.minimum.at(boxes[:, 0], found, columns)
    np.minimum.at(boxes[:, 1], found, lines)
    np.maximum.at(boxes[:, 2], found, columns)
    np.maximum.at(boxes[:, 3], found, lines)
    for record in records:
        kind = record["terrain"]
        size_mean, spacing = SYMBOLS[kind]["size"], np.array(SYMBOLS[kind]["spacing"])
        rng = np.random.default_rng(record["id"])
        left, top, right, bottom = boxes[record["id"]]
        feet = np.empty((0, 2))
        spots = rng.integers((left, top), (right + 1, bottom + 1), (TRIES, 2)).tolist()
        if kind == "city" and record["city"]:
            spots.sort(key=lambda spot: math.dist(record["city"]["position"], spot))
        for x, foot in spots:
            size = round(size_mean * rng.uniform(0.85, 1.15))
            cell = list(SYMBOLS).index(kind) * VARIANTS + int(rng.integers(VARIANTS))
            if kind == "city" and len(feet) == HOUSES:
                break
            if (np.hypot(*((feet - (x, foot)) / spacing).T) < 1).any() or not _fits(ids, record["id"], x, foot, size, drawn[cell]):
                continue
            feet = np.vstack([feet, (x, foot)])
            placed.append([cell, x, foot, size])
    return sorted(placed, key=lambda symbol: (symbol[2], symbol[1]))


def _cell(sheet: Image.Image, index: int) -> Image.Image:
    left, top = index % VARIANTS * CELL, index // VARIANTS * CELL
    return sheet.crop((left, top, left + CELL, top + CELL))


def _fits(ids: np.ndarray, province: int, x: int, foot: int, size: int, drawn: tuple) -> bool:
    """Whether the drawn part of the symbol, plus the gap, lies inside the province."""
    left = math.floor(x - size / 2 + drawn[0] * size / CELL) - BORDER_GAP
    top = math.floor(foot - size + drawn[1] * size / CELL) - BORDER_GAP
    right = math.ceil(x - size / 2 + drawn[2] * size / CELL) + BORDER_GAP
    bottom = math.ceil(foot - size + drawn[3] * size / CELL) + BORDER_GAP
    if top < 0 or left < 0 or bottom > ids.shape[0] or right > ids.shape[1]:
        return False
    return bool((ids[top:bottom, left:right] == province).all())
