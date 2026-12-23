"""Pack the miniatures and the signs of the map counters into one atlas (ADR-053). All shapes are our own.

game/tools/miniatures.gd renders the models first. Here they are painted like old table-top miniatures: a dark wash in the
creases, light on the edges, dust from below. Signs are drawn in screen pixels at ui_scale 1, inside a cell of CELL.
"""

import json
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

ROOT = Path(__file__).resolve().parent.parent
RENDERS = ROOT / "out" / "miniatures"
ATLAS_PNG = ROOT / "game" / "data" / "unit_art.png"
ATLAS_JSON = ROOT / "game" / "data" / "unit_art.json"
CELL = (64, 56)
SCALE = 4  # atlas pixels per screen pixel; close up on a dense tablet a figure is drawn at about 4
SMOOTH = 3  # signs are drawn this much larger, then scaled down
GROUND = 51  # the line figures stand on
COLUMNS = 8
ARMIES = ("DEU", "POL", "FRA", "GBR")
FIGURES = ("infantry", "infantry_fire", "armour", "armoured_car", "motorised", "motorised_fire", "anti_tank", "artillery")
SYMBOLS = ("infantry", "motorised", "armour", "armoured_car", "artillery", "anti_tank", "unknown")
SIGNS = ("base", "shadow", "ring", "smoke", "burst", "eye", "white")
CELLS = tuple(f"{a}_{f}" for a in ARMIES for f in FIGURES) + tuple(f"{s}_symbol" for s in SYMBOLS) + SIGNS
FIGURE_BOX = (58, 48)  # the most a figure fills of its cell

INK = (29, 23, 16)
PAPER = (205, 191, 155)
WHITE = (255, 255, 255)
DUST = np.array([0.46, 0.40, 0.28])
VARNISH = np.array([1.05, 1.0, 0.90])


class Pen:
    def __init__(self):
        self.k = SCALE * SMOOTH
        self.image = Image.new("RGBA", (CELL[0] * self.k, CELL[1] * self.k))
        self.draw = ImageDraw.Draw(self.image)

    def poly(self, colour, *points):
        self.draw.polygon([(x * self.k, y * self.k) for x, y in points], fill=colour)

    def oval(self, colour, x, y, rx, ry=None):
        ry = ry or rx
        self.draw.ellipse([(x - rx) * self.k, (y - ry) * self.k, (x + rx) * self.k, (y + ry) * self.k], fill=colour)

    def limb(self, colour, width, *points):
        """A line with round ends and joints."""
        self.draw.line([(x * self.k, y * self.k) for x, y in points], fill=colour, width=round(width * self.k))
        for x, y in points:
            self.oval(colour, x, y, width / 2)

    def done(self):
        return self.image.resize((CELL[0] * SCALE, CELL[1] * SCALE), Image.Resampling.BOX)


def paint(render: Image.Image) -> Image.Image:
    """The plain render of a model as a painted miniature."""
    pixels = np.asarray(render.convert("RGBA")).astype(np.float32) / 255
    colour, alpha = pixels[..., :3], pixels[..., 3]
    light = colour.mean(axis=2)
    reach = 7
    around = ndimage.gaussian_filter(light * alpha, reach) / np.maximum(ndimage.gaussian_filter(alpha, reach), 0.02)
    edge = np.clip(light - around, -0.25, 0.25)[..., None]
    result = colour * (1 + np.minimum(edge, 0) * 3.0) + np.maximum(edge, 0) * np.array([0.6, 0.55, 0.42])
    speckle = ndimage.zoom(np.random.default_rng(3).random((render.height // 8 + 2, render.width // 8 + 2)), 8, order=1)
    result *= (0.94 + 0.12 * speckle[: render.height, : render.width])[..., None]
    rows = np.flatnonzero(alpha.max(axis=1) > 0.5)
    dust = np.clip((np.arange(render.height) - rows[0]) / (rows[-1] - rows[0]), 0, 1)[:, None, None] ** 4 * 0.25
    result = result * (1 - dust) + DUST * dust
    grey = result.mean(axis=2, keepdims=True)
    result = np.clip((grey + (result - grey) * 0.8) * 1.22, 0, 1) * VARNISH
    return Image.fromarray(np.round(np.clip(np.dstack([result, alpha]), 0, 1) * 255).astype(np.uint8))


def figures(folder: Path, army: str, muzzles: dict) -> tuple[dict, dict]:
    """The cells of an army, and where each gun ends, from the middle of the ground line."""
    cells, ends = {}, {}
    size = (CELL[0] * SCALE, CELL[1] * SCALE)
    for figure in FIGURES:
        if figure.endswith("_fire"):
            continue
        names = [f"{army}_{name}" for name in (figure, figure + "_fire") if name in FIGURES]
        renders = [Image.open(folder / f"{name}.png").convert("RGBA") for name in names]
        # A figure and its battle pose share one frame, so it doesn't jump or grow when the shooting starts.
        boxes = np.array([render.getchannel("A").point(lambda a: 255 * (a > 40)).getbbox() for render in renders])
        left, top, right, bottom = *boxes[:, :2].min(axis=0), *boxes[:, 2:].max(axis=0)
        shrink = min(FIGURE_BOX[0] * SCALE / (right - left), FIGURE_BOX[1] * SCALE / (bottom - top))
        for name, render in zip(names, renders):
            small = paint(render).resize((round(render.width * shrink), round(render.height * shrink)), Image.Resampling.LANCZOS)
            x, y = round(size[0] / 2 - (left + right) / 2 * shrink), round(GROUND * SCALE - bottom * shrink)
            figure_only = Image.new("RGBA", size)
            figure_only.paste(small, (x, y))
            cells[name] = _outlined(figure_only)
            if name in muzzles:
                end = muzzles[name]
                ends[name] = [round((x + end[0] * shrink) / SCALE - CELL[0] / 2, 1), round((y + end[1] * shrink) / SCALE - GROUND, 1)]
    return cells, ends


def _outlined(figure: Image.Image) -> Image.Image:
    """The figure with a thin dark edge, which keeps it clear of the map."""
    edge = figure.getchannel("A").filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(0.7)).point(lambda a: a * 0.85)
    result = Image.new("RGBA", figure.size, INK + (255,))
    result.putalpha(edge)
    result.alpha_composite(figure)
    return result


def symbol(kind: str) -> Image.Image:
    """A unit type as it is drawn on staff maps, in white for the game to tint."""
    pen = Pen()
    left, top, right, bottom, w = 5, 10, 59, 46, 4.2
    middle, height = (left + right) / 2, (top + bottom) / 2
    pen.limb(WHITE, w, (left, top), (right, top), (right, bottom), (left, bottom), (left, top))
    if kind in ("infantry", "motorised"):
        pen.limb(WHITE, w, (left, top), (right, bottom))
        pen.limb(WHITE, w, (left, bottom), (right, top))
    if kind == "motorised":
        for x in (20, 44):
            pen.oval(WHITE, x, 50.5, 3.4)
    if kind in ("armour", "armoured_car"):
        pen.oval(WHITE, middle, height, 19, 10.5)
        pen.oval((255, 255, 255, 0), middle, height, 19 - w, 10.5 - w)
    if kind == "armoured_car":
        pen.limb(WHITE, w, (left, bottom), (right, top))
    if kind == "artillery":
        pen.oval(WHITE, middle, height, 8)
    if kind == "anti_tank":
        pen.limb(WHITE, w, (left, bottom), (middle, top), (right, bottom))
    if kind == "unknown":
        arc = [(middle + 6.5 * math.cos(a), 23 + 6.5 * math.sin(a)) for a in np.linspace(math.pi, math.tau + 1.0, 30)]
        pen.limb(WHITE, 4, *arc, (middle, 32), (middle, 33.5))
        pen.oval(WHITE, middle, 40, 2.6)
    return _all_white(pen.done())


def _all_white(image: Image.Image) -> Image.Image:
    """White under the soft edges too, so a tint has no dark rim."""
    result = Image.new("RGBA", image.size, WHITE + (0,))
    result.putalpha(image.getchannel("A"))
    pixels = np.array(result)
    pixels[pixels[..., 3] == 0] = 0
    return Image.fromarray(pixels)


def base() -> Image.Image:
    """The round base under a miniature, in greys for the game to tint in the country's colour."""
    pen = Pen()
    pen.oval((20, 20, 20), 32, 31.2, 29.6, 11.6)
    pen.oval((110, 110, 110), 32, 30.4, 28.6, 10.8)
    pen.oval((255, 255, 255), 32, 28, 28.6, 10.8)
    pen.oval((196, 196, 196), 32, 28.2, 27, 9.8)
    return pen.done()


def shadow() -> Image.Image:
    pen = Pen()
    pen.oval((0, 0, 0, 255), 32, 28, 27, 11)
    return pen.done().filter(ImageFilter.GaussianBlur(1.2 * SCALE))


def ring() -> Image.Image:
    """Lies around the base of a selected miniature."""
    pen = Pen()
    pen.oval(WHITE, 32, 28, 30.5, 13.5)
    return _all_white(pen.done())


def eye() -> Image.Image:
    """The sign on scouts among the enemy: an eye on a disc."""
    pen = Pen()
    pen.oval(INK, 32, 28, 26)
    pen.oval(PAPER, 32, 28, 23.6)
    lid = [(32 + math.cos(a) * 19, 28 + math.sin(a) * abs(math.sin(a)) ** 0.3 * 11) for a in (math.tau * i / 60 for i in range(60))]
    pen.poly(INK, *lid)
    pen.poly((236, 226, 198), *[(32 + (x - 32) * 0.82, 28 + (y - 28) * 0.74) for x, y in lid])
    pen.oval(INK, 32, 28, 6.6)
    pen.oval((236, 226, 198), 34, 26, 1.9)
    return pen.done()


def smoke() -> Image.Image:
    """A soft billow, light so the game can tint it."""
    pen = Pen()
    lobes = ((32, 30, 12), (22, 32, 8), (42, 32, 8.5), (27, 23, 8.5), (38, 22, 8), (33, 37, 8))
    for x, y, r in lobes:
        pen.oval((190, 184, 172), x, y, r)
    for x, y, r in lobes:
        pen.oval((236, 230, 216), x - r * 0.2, y - r * 0.25, r * 0.65)
    cloud = _soft(pen.done(), 2.6)
    grain = ndimage.gaussian_filter(np.random.default_rng(5).random((cloud.height, cloud.width)), 1.6 * SCALE)
    grain = (grain - grain.min()) / (grain.max() - grain.min())
    cloud.putalpha(Image.fromarray(np.round(np.asarray(cloud)[..., 3] * np.minimum(0.8 + 0.7 * grain, 255 / np.maximum(np.asarray(cloud)[..., 3], 1))).astype(np.uint8)))
    return cloud


def burst() -> Image.Image:
    """A muzzle flash or shell burst: a ragged cloud of fire, white hot in the middle, dark at its edge."""
    pen = Pen()
    rng = random.Random(4)
    spikes = [(math.tau * i / 26, rng.uniform(0.62, 1.0)) for i in range(26)]
    for colour, r in (((74, 34, 20), 22), ((160, 74, 28), 18), ((226, 156, 74), 12.5), ((255, 240, 206), 7.5)):
        pen.poly(colour, *[(32 + math.cos(a) * r * f, 28 + math.sin(a) * r * f) for a, f in spikes])
    return _soft(pen.done(), 1.3)


def _soft(image: Image.Image, radius: float) -> Image.Image:
    """Blurred, without mixing in black from the clear part around it."""
    pixels = np.asarray(image).astype(np.float32) / 255
    blur = (radius * SCALE, radius * SCALE, 0)
    alpha = ndimage.gaussian_filter(pixels[..., 3:], blur)
    colour = ndimage.gaussian_filter(pixels[..., :3] * pixels[..., 3:], blur) / np.maximum(alpha, 0.001)
    alpha[alpha < 0.012] = 0
    return Image.fromarray(np.round(np.clip(np.dstack([colour, alpha]), 0, 1) * 255).astype(np.uint8))


def white() -> Image.Image:
    """Solid in the middle, where the game takes it from for cards, tags and bars."""
    pen = Pen()
    pen.poly(WHITE, (16, 12), (48, 12), (48, 44), (16, 44))
    return pen.done()


def build(folder: Path) -> tuple[Image.Image, dict]:
    """The atlas, and what the game needs to know of it."""
    muzzles = json.loads((folder / "muzzles.json").read_text())
    cells, ends = {}, {}
    for army in ARMIES:
        found, guns = figures(folder, army, muzzles)
        cells |= found
        ends |= guns
    cells |= {f"{kind}_symbol": symbol(kind) for kind in SYMBOLS}
    cells |= {name: globals()[name]() for name in SIGNS}
    size = (CELL[0] * SCALE, CELL[1] * SCALE)
    atlas = Image.new("RGBA", (size[0] * COLUMNS, size[1] * -(-len(CELLS) // COLUMNS)))
    places = {}
    for i, name in enumerate(CELLS):
        row, column = divmod(i, COLUMNS)
        places[name] = [column, row]
        atlas.paste(cells[name], (column * size[0], row * size[1]))
    return atlas, {"cell": CELL, "scale": SCALE, "ground": GROUND, "cells": places, "muzzles": ends}


if __name__ == "__main__":
    drawn, facts = build(RENDERS)
    drawn.save(ATLAS_PNG, optimize=True)
    ATLAS_JSON.write_text(json.dumps(facts, indent=1) + "\n")
