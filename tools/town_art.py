"""The pen-and-wash drawing of a town for the front page: a church between houses."""

import math

import numpy as np
from PIL import Image, ImageDraw

SIZE = 128
SUPERSAMPLE = 4
INK = (62, 44, 28, 215)


class Pen:
    """Draws in coordinates from 0 to 1 with a slightly unsteady hand."""

    def __init__(self, rng: np.random.Generator):
        self.rng = rng
        self.scale = SIZE * SUPERSAMPLE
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
        return self.image.resize((SIZE, SIZE), Image.LANCZOS)


def town() -> Image.Image:
    pen = Pen(np.random.default_rng([4, 1]))
    wall, roof, side = (236, 222, 192, 235), (150, 66, 48, 235), (176, 156, 126, 235)

    def house(x: float, base: float, w: float, h: float) -> None:
        depth = w * 0.45
        rise = 0.12
        pen.shape([(x + w, base), (x + w, base - h), (x + w + depth, base - h), (x + w + depth, base)], side, 0.018, 0.002)
        pen.shape([(x + w / 2, base - h - rise), (x + w, base - h), (x + w + depth, base - h), (x + w / 2 + depth, base - h - rise)], roof, 0.018, 0.002)
        pen.shape([(x, base), (x, base - h), (x + w / 2, base - h - rise), (x + w, base - h), (x + w, base)], wall, 0.018, 0.002)
        pen.line([(x + w * 0.5, base - h * 0.35), (x + w * 0.5, base - h * 0.6)], 0.035, wobble=0)

    house(0.56, 0.72, 0.22, 0.2)
    pen.shape([(0.32, 0.74), (0.32, 0.36), (0.48, 0.36), (0.48, 0.74)], wall, 0.018, 0.002)
    pen.shape([(0.3, 0.37), (0.4, 0.1), (0.5, 0.37)], (84, 92, 100, 235), 0.018, 0.002)
    house(0.12, 0.9, 0.24, 0.18)
    house(0.52, 0.92, 0.2, 0.14)
    return pen.result()
