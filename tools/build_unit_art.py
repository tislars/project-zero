"""Draw the unit and battle sprites of the map counters into one atlas. All shapes are our own.

Shapes are given in screen pixels at ui_scale 1, inside a cell of CELL; figures face right and stand on GROUND.
"""

import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ATLAS_PNG = Path(__file__).resolve().parent.parent / "game" / "data" / "unit_art.png"
CELL = (64, 56)
SCALE = 3  # atlas pixels per screen pixel; a dense tablet draws at about 2
SMOOTH = 4  # drawn this much larger, then scaled down
GROUND = 51
COLUMNS = 4
# A _paint cell holds only the cloth, helmet and hull of its figure, in greys the game tints in the owner's colour.
CELLS = (
    "infantry", "infantry_fire", "armour", "infantry_small",
    "infantry_paint", "infantry_fire_paint", "armour_paint", "smoke",
    "burst", "badge", "white", "motorised_small",
    "motorised", "motorised_fire", "anti_tank", "anti_tank_small",
    "motorised_paint", "motorised_fire_paint", "anti_tank_paint", "artillery_small",
    "artillery", "artillery_paint", "eye", "armoured_car_small",
    "armoured_car", "armoured_car_paint",
)

INK = (23, 18, 13)
PAPER = (242, 235, 214)
CLOTH = (128, 118, 78)
CLOTH_DARK = (92, 84, 54)
CLOTH_LIGHT = (160, 148, 102)
HELMET = (104, 108, 72)
HELMET_LIGHT = (148, 150, 108)
SKIN = (222, 176, 134)
LEATHER = (78, 52, 32)
STRAP = (196, 176, 126)
WOOD = (134, 78, 38)
STEEL = (62, 60, 58)
HULL = (118, 116, 74)
HULL_DARK = (82, 82, 52)
HULL_LIGHT = (156, 152, 104)
TRACK = (56, 50, 44)
WHEEL = (112, 104, 82)
GLASS = (176, 200, 204)
LAMP = (250, 226, 150)
PAINTED = {CLOTH, CLOTH_DARK, CLOTH_LIGHT, HELMET, HELMET_LIGHT, HULL, HULL_DARK, HULL_LIGHT}


class Paint:
    """Draws painted colours as grey and rubs out where anything else covers them."""

    def __init__(self, draw):
        self.draw = draw

    def __getattr__(self, shape):
        def paint(points, fill, **options):
            grey = min(255, round(sum(fill) / 3 * 1.75))
            getattr(self.draw, shape)(points, fill=(grey, grey, grey, 255) if fill in PAINTED else (0, 0, 0, 0), **options)

        return paint


class Pen:
    def __init__(self, paint=False):
        self.k = SCALE * SMOOTH
        self.paint = paint
        self.image = Image.new("RGBA", (CELL[0] * self.k, CELL[1] * self.k))
        self.draw = ImageDraw.Draw(self.image)
        if paint:
            self.draw = Paint(self.draw)

    def poly(self, colour, *points):
        self.draw.polygon([(x * self.k, y * self.k) for x, y in points], fill=colour)

    def oval(self, colour, x, y, rx, ry=None):
        ry = ry or rx
        self.draw.ellipse([(x - rx) * self.k, (y - ry) * self.k, (x + rx) * self.k, (y + ry) * self.k], fill=colour)

    def dome(self, colour, x, y, rx, ry):
        """The upper half of an oval, flat side on y."""
        self.draw.pieslice([(x - rx) * self.k, (y - ry) * self.k, (x + rx) * self.k, (y + ry) * self.k], start=180, end=360, fill=colour)

    def limb(self, colour, width, *points):
        """A line with round ends and joints."""
        self.draw.line([(x * self.k, y * self.k) for x, y in points], fill=colour, width=round(width * self.k))
        for x, y in points:
            self.oval(colour, x, y, width / 2)

    def outlined(self, directions=16):
        """The drawing with an ink line around it and a thin paper edge around that, like a cut-out. Art shown larger
        than in the atlas needs more directions for a smooth line."""
        if self.paint:
            return self.image
        alpha = self.image.getchannel("A")
        result = Image.new("RGBA", self.image.size)
        for colour, reach in ((PAPER, 1.9), (INK, 1.1)):
            result.paste(Image.new("RGBA", self.image.size, colour + (255,)), mask=_grown(alpha, reach * self.k, directions))
        result.alpha_composite(self.image)
        return result


def _grown(alpha, reach, directions):
    """The mask grown by reach pixels, with round corners."""
    grown = alpha
    steps = 6
    for i in range(directions):
        angle = math.tau * i / directions
        for step in range(1, steps + 1):
            r = reach * step / steps
            grown = ImageChops.lighter(grown, ImageChops.offset(alpha, round(math.cos(angle) * r), round(math.sin(angle) * r)))
    return grown


def _head(pen, x, y, size=1.0):
    """A head looking right, under a round steel helmet; (x, y) is the middle of the helmet's rim."""
    s = size
    pen.oval(SKIN, x + 0.6 * s, y + 2.2 * s, 4.4 * s, 4.6 * s)
    pen.poly(SKIN, (x + 4 * s, y + 0.5 * s), (x + 6.2 * s, y + 3 * s), (x + 4 * s, y + 4 * s))
    pen.limb(LEATHER, 0.9 * s, (x - 1.5 * s, y), (x - 0.4 * s, y + 5 * s), (x + 2.2 * s, y + 6.4 * s))
    pen.oval(INK, x + 3 * s, y + 2 * s, 0.75 * s)
    pen.dome(HELMET, x, y + 0.6 * s, 7 * s, 8.4 * s)
    pen.dome(HELMET_LIGHT, x - 0.8 * s, y - 1.6 * s, 4.4 * s, 4.8 * s)
    pen.dome(HELMET, x - 0.4 * s, y - 1.2 * s, 5 * s, 3.4 * s)
    pen.limb(CLOTH_DARK, 1.6 * s, (x - 7.4 * s, y + 0.9 * s), (x + 7.8 * s, y + 0.9 * s))


def _rifle(pen, butt, muzzle):
    """A bolt-action rifle: wooden stock over most of its length, steel barrel past it."""
    def at(f, drop=0.0):
        dx, dy = muzzle[0] - butt[0], muzzle[1] - butt[1]
        length = math.hypot(dx, dy)
        return (butt[0] + dx * f - dy / length * drop, butt[1] + dy * f + dx / length * drop)

    pen.limb(STEEL, 1.7, at(0.3), at(1.0))
    pen.limb(WOOD, 2.6, at(0.25, 0.5), at(0.74, 0.4))
    pen.poly(WOOD, at(0.0, -0.6), at(0.0, 4.2), at(0.3, 1.8), at(0.3, -0.8))
    pen.limb(STEEL, 1.1, at(0.36), at(0.33, 3))


def infantry(paint=False):
    """Marching, rifle held across the chest."""
    pen = Pen(paint)
    pen.limb(CLOTH_DARK, 5.4, (30, 34), (27, 41), (21.5, 46))
    pen.limb(LEATHER, 4.6, (22.4, 45), (20, 48.4), (23, 49.2))
    pen.limb(CLOTH, 5.8, (32, 34), (37, 40.5), (37, 46))
    pen.limb(LEATHER, 4.8, (37, 46), (37, 49), (41, 49.2))
    pen.poly(LEATHER, (21, 20), (26, 19), (26, 31), (21, 30))
    pen.poly(CLOTH, (26, 18), (36, 18), (38, 25), (37, 36), (26, 36), (25, 26))
    pen.poly(CLOTH_LIGHT, (33, 18.5), (36, 18.5), (37.6, 25), (36.8, 30), (34, 30))
    pen.limb(STRAP, 1.5, (28, 18.5), (34.5, 31))
    pen.limb(LEATHER, 2.2, (26.5, 32), (36.8, 32))
    pen.limb(CLOTH_DARK, 4.4, (35.5, 21), (41, 25), (43, 21))
    _rifle(pen, (23, 34.5), (49.5, 10.5))
    pen.oval(SKIN, 42.4, 19, 2.3)
    pen.limb(CLOTH_LIGHT, 4.6, (28, 21), (26.5, 28.5), (31, 29.5))
    pen.oval(SKIN, 32, 28.6, 2.3)
    _head(pen, 32.5, 11.8)
    return pen.outlined()


def infantry_fire(paint=False):
    """Braced, rifle at the shoulder, aiming right."""
    pen = Pen(paint)
    pen.limb(CLOTH_DARK, 5.4, (28, 35), (22.5, 41), (17.5, 46.5))
    pen.limb(LEATHER, 4.6, (17.5, 46), (15.6, 49), (19, 49.2))
    pen.limb(CLOTH, 5.8, (30, 35), (37.5, 39.5), (37, 46))
    pen.limb(LEATHER, 4.8, (37, 46), (37, 49), (41, 49.2))
    pen.poly(LEATHER, (18.5, 22), (23.5, 20), (25, 32), (20, 32))
    pen.poly(CLOTH, (25, 19), (35, 19), (36, 27), (34.5, 37), (24.5, 37), (23, 27))
    pen.poly(CLOTH_LIGHT, (31.5, 25), (35.6, 24), (35.4, 30), (32, 31))
    pen.limb(STRAP, 1.5, (26.5, 20), (32.5, 32))
    pen.limb(LEATHER, 2.2, (24.8, 33), (34.8, 33))
    pen.limb(CLOTH_DARK, 4.4, (34, 23.5), (42, 26), (44.5, 21.5))
    _head(pen, 32, 12.4)
    _rifle(pen, (31.5, 20), (60, 20))
    pen.oval(SKIN, 45.5, 21.4, 2.3)
    pen.limb(CLOTH_LIGHT, 4.6, (28, 22.5), (31, 28.5), (38.5, 23.6))
    pen.oval(SKIN, 39.6, 22.6, 2.2)
    return pen.outlined()


def infantry_small():
    """Head and shoulders, for the small counter."""
    pen = Pen()
    pen.poly(CLOTH, (13, 51), (15, 41), (24, 36), (40, 36), (49, 41), (51, 51))
    pen.poly(CLOTH_LIGHT, (27, 36), (38, 36), (34, 44))
    pen.limb(STRAP, 3, (20, 39), (25, 50))
    pen.limb(STRAP, 3, (44, 39), (40, 50))
    _head(pen, 31, 21.5, 2.3)
    return pen.outlined()


def armour(paint=False):
    """A medium tank, seen from the side."""
    pen = Pen(paint)
    pen.limb(STEEL, 2.6, (40, 28.5), (58, 27.6))
    pen.limb(STEEL, 3.8, (56, 27.7), (58.5, 27.5))
    pen.limb(HULL_DARK, 4.2, (38, 28.6), (44, 28.3))
    pen.limb(INK, 0.6, (17, 26), (14, 11))
    pen.poly(HULL_DARK, (22, 20.5), (24, 17.5), (31, 17.5), (32.6, 20.5))
    pen.poly(HULL, (15, 33), (16, 23), (20, 20), (36, 20), (41, 25), (41.5, 33))
    pen.poly(HULL_LIGHT, (16.4, 23), (20, 20), (36, 20), (38.6, 22.6))
    pen.poly(HULL_DARK, (15, 33), (15.4, 29.6), (41.3, 29.6), (41.5, 33))
    pen.poly(HULL, (4, 40), (5.5, 33), (10, 31.4), (45, 31.4), (54, 37), (55, 40))
    pen.poly(HULL_LIGHT, (5.5, 33.2), (10, 31.4), (45, 31.4), (48.4, 33.4))
    pen.limb(HULL_DARK, 0.9, (29, 34), (29, 38))
    pen.limb(HULL_DARK, 0.9, (43, 34), (43, 38))
    pen.poly(TRACK, (3, 41), (6, 37.5), (54, 37.5), (57.5, 41), (57, 45), (51, 50.4), (10, 50.4), (3.6, 45.4))
    for x in range(8, 54, 4):
        pen.poly(INK, (x, 48.9), (x + 1.4, 48.9), (x + 1.4, 50.4), (x, 50.4))
    for x, y, r in ((8, 42.2, 3), (52.6, 42, 3), (16.4, 44.4, 4.2), (25.6, 44.4, 4.2), (34.8, 44.4, 4.2), (44, 44.4, 4.2)):
        pen.oval(INK, x, y, r + 0.7)
        pen.oval(WHEEL, x, y, r)
        pen.oval(INK, x, y, r * 0.35)
    pen.poly(HULL, (4, 40.4), (4.4, 37), (54.4, 37), (55.4, 40.4))
    pen.limb(HULL_DARK, 0.8, (4.6, 40.6), (55, 40.6))
    return pen.outlined()


def _wheel(pen, x, y, r):
    """A road wheel: a rubber tyre around a steel disc."""
    pen.oval(INK, x, y, r)
    pen.oval(TRACK, x, y, r - 0.7)
    pen.oval(WHEEL, x, y, r * 0.58)
    pen.oval(INK, x, y, r * 0.22)


def _gun(pen):
    """A light anti-tank gun with its trail on the ground: a low sloping shield, a long thin barrel and rubber tyres."""
    pen.limb(HULL_DARK, 3, (35, 41.5), (22, 46.4), (9, 48.6))
    pen.poly(STEEL, (6.4, 45.4), (9.6, 46), (9.6, 50.2), (6.8, 50.2))
    pen.limb(STEEL, 2.6, (36, 30.6), (57, 29.5))
    pen.limb(STEEL, 4.2, (54, 29.7), (57.2, 29.5))
    pen.limb(HULL_DARK, 4.4, (38, 31.8), (48.6, 31.2))
    pen.poly(STEEL, (27.6, 28.4), (36, 28), (36, 34.4), (28.6, 34.8))
    pen.poly(HULL, (33.4, 18.6), (38.6, 19.4), (45.6, 41), (40, 43))
    pen.poly(HULL_LIGHT, (36.8, 19.1), (38.6, 19.4), (45.6, 41), (43.4, 41.8))
    pen.limb(HULL_DARK, 0.9, (36.4, 27), (41, 25.8))
    _wheel(pen, 37.4, 42.8, 7.4)


def anti_tank(paint=False):
    """A towed anti-tank gun, its gunner kneeling behind the shield."""
    pen = Pen(paint)
    pen.limb(CLOTH_DARK, 5, (18, 38), (12.5, 43.6), (7.6, 47.4))
    pen.limb(CLOTH, 5.4, (18.6, 38), (25.4, 40), (25, 46))
    pen.limb(LEATHER, 4.4, (25, 46), (25, 48.8), (28.4, 49))
    pen.poly(CLOTH, (13.4, 24.6), (22.4, 24.6), (24, 31), (22.6, 40), (13.6, 40), (12.4, 31))
    pen.limb(STRAP, 1.4, (15, 25), (21, 36.6))
    pen.limb(LEATHER, 2, (13.8, 37), (22.6, 37))
    _gun(pen)
    pen.limb(CLOTH_LIGHT, 4.2, (16.6, 27.6), (20, 33.2), (27, 32.4))
    pen.oval(SKIN, 28.2, 32.2, 2.1)
    _head(pen, 19.4, 18.6, 0.92)
    return pen.outlined()


def anti_tank_small():
    """The gun alone, larger and simpler, for the small counter."""
    pen = Pen()
    pen.limb(HULL_DARK, 4.6, (27, 39), (6.6, 47.6))
    pen.limb(STEEL, 4, (22, 23.6), (58, 21.6))
    pen.limb(STEEL, 6.4, (53.6, 21.9), (57, 21.7))
    pen.limb(HULL_DARK, 6.4, (28, 25), (42, 24.2))
    pen.poly(STEEL, (11, 20), (22, 19.6), (22, 28.6), (12, 29))
    pen.poly(HULL, (18.6, 9), (26.6, 10.4), (36, 38), (27, 41))
    pen.poly(HULL_LIGHT, (24, 10), (26.6, 10.4), (36, 38), (32.6, 39))
    _wheel(pen, 26, 38.6, 11.4)
    return pen.outlined()


def _spoked_wheel(pen, x, y, r):
    """The tall wheel of a field gun."""
    pen.oval(INK, x, y, r)
    pen.oval(WHEEL, x, y, r - 0.7)
    pen.oval(TRACK, x, y, r - 2.3)
    for i in range(5):
        dx, dy = math.cos(math.pi * i / 5) * (r - 1.6), math.sin(math.pi * i / 5) * (r - 1.6)
        pen.limb(WHEEL, 1.3, (x - dx, y - dy), (x + dx, y + dy))
    pen.oval(INK, x, y, r * 0.27)
    pen.oval(WHEEL, x, y, r * 0.15)


def artillery(paint=False):
    """A field howitzer, its thick barrel raised high over tall wheels, and a gunner with the next shell."""
    pen = Pen(paint)
    pen.limb(CLOTH_DARK, 4.4, (11.6, 38), (8.6, 43), (8.4, 47.6))
    pen.limb(CLOTH, 4.8, (12.4, 38), (15.6, 43), (15.4, 47.4))
    pen.limb(LEATHER, 3.6, (15.4, 47.4), (15.6, 49), (18.4, 49.2))
    pen.limb(LEATHER, 3.6, (8.4, 47.4), (8.6, 49), (11.2, 49.2))
    pen.poly(CLOTH, (7.8, 26), (15.6, 26), (17, 32), (15.8, 40), (8, 40), (6.8, 32))
    pen.limb(LEATHER, 1.8, (8.2, 37), (15.8, 37))
    pen.limb(HULL_DARK, 3.6, (36, 40), (24, 46), (18.6, 48.8))
    pen.limb(STEEL, 4.4, (30, 33.6), (57, 11))
    pen.limb(STEEL, 6, (54.4, 13.2), (57.6, 10.5))
    pen.limb(HULL_DARK, 7.4, (28.6, 34.8), (43, 22.8))
    pen.limb(HULL_LIGHT, 2, (29.4, 32.4), (42, 21.8))
    pen.poly(STEEL, (23.4, 34.6), (28.6, 30.4), (32.6, 35.4), (27.4, 39.8))
    pen.poly(HULL, (36, 19), (41, 21.4), (45.4, 38), (39, 41))
    pen.poly(HULL_LIGHT, (39.4, 20.6), (41, 21.4), (45.4, 38), (43, 39.2))
    _spoked_wheel(pen, 37.6, 40.2, 10)
    pen.limb(LAMP, 3.6, (17.6, 33.2), (24.4, 30.6))
    pen.limb(CLOTH_LIGHT, 3.6, (11, 28.6), (13.6, 34), (18.6, 33.4))
    pen.oval(SKIN, 19.4, 33.2, 1.8)
    _head(pen, 12.2, 20.8, 0.8)
    return pen.outlined()


def artillery_small():
    """The howitzer alone, larger and simpler, for the small counter."""
    pen = Pen()
    pen.limb(HULL_DARK, 5, (27, 40), (7, 47.6))
    pen.limb(STEEL, 7, (18, 34), (55, 9.6))
    pen.limb(STEEL, 9.4, (50.6, 12.5), (54.6, 9.9))
    pen.limb(HULL, 11, (17, 34.6), (33, 24.1))
    pen.limb(HULL_LIGHT, 3, (16.6, 31.6), (31.4, 21.8))
    _spoked_wheel(pen, 28, 37, 13)
    return pen.outlined()


def _passenger(pen, x, y, size):
    """A soldier sitting in the back of a truck, down to the chest; (x, y) as for the head."""
    pen.poly(CLOTH, (x - 5.4 * size, y + 20 * size), (x - 5 * size, y + 8 * size), (x + 4.6 * size, y + 7 * size), (x + 6 * size, y + 20 * size))
    _head(pen, x, y, size)


def _truck(pen):
    """An army truck with an open back. The bed's side hides what sits in it, so draw the passengers first."""
    pen.poly(INK, (5, 41), (58, 41), (58, 44), (5, 44))
    pen.poly(HULL, (3.6, 28.6), (36, 28.6), (36, 41.4), (3.6, 41.4))
    pen.poly(HULL_LIGHT, (3.6, 28.6), (36, 28.6), (36, 30.6), (3.6, 30.6))
    pen.limb(HULL_DARK, 0.8, (3.8, 35), (35.8, 35))
    for x in (11.4, 19.6, 27.8):
        pen.limb(HULL_DARK, 1.3, (x, 30.8), (x, 41))
    pen.poly(HULL, (37.6, 20), (46.4, 20), (49.4, 29.6), (59, 31.4), (60, 33), (60, 42), (37.6, 42))
    pen.poly(HULL_LIGHT, (37, 18.8), (47, 18.8), (47.4, 21), (37, 21))
    pen.poly(HULL_LIGHT, (49.4, 29.6), (59, 31.4), (59.6, 32.8), (48.4, 31.6))
    pen.poly(GLASS, (40, 22.6), (45.2, 22.6), (47.2, 29.6), (40, 29.6))
    pen.limb(HULL_DARK, 0.9, (39.2, 31.6), (39.2, 41.4))
    for x in (53, 55.4, 57.8):
        pen.limb(HULL_DARK, 0.8, (x, 34.4), (x, 37.4))
    pen.dome(HULL_DARK, 50.6, 43.8, 8.4, 7.4)
    pen.dome(HULL_DARK, 13.6, 43.8, 8.4, 6.6)
    _wheel(pen, 50.6, 44.4, 5.9)
    _wheel(pen, 13.6, 44.4, 5.9)
    pen.oval(LAMP, 59, 35.6, 1.7)


def motorised(paint=False):
    """Infantry in the back of a truck."""
    pen = Pen(paint)
    for x in (9.6, 19.8, 30):
        _passenger(pen, x, 19.4, 0.68)
    _truck(pen)
    return pen.outlined()


def motorised_fire(paint=False):
    """The same, one of them up and firing over the cab."""
    pen = Pen(paint)
    for x in (8.6, 17.4):
        _passenger(pen, x, 21, 0.62)
    _passenger(pen, 27.6, 12.6, 0.78)
    _rifle(pen, (27.4, 17.6), (55, 15.4))
    pen.limb(CLOTH_LIGHT, 3.6, (25, 20.4), (29, 24), (36, 18.6))
    pen.oval(SKIN, 37, 17.8, 1.8)
    _truck(pen)
    return pen.outlined()


def motorised_small():
    """The truck with fewer and larger parts, for the small counter."""
    pen = Pen()
    for x in (12, 27):
        _passenger(pen, x, 17, 1.0)
    pen.poly(HULL, (3.6, 27), (38, 27), (38, 43), (3.6, 43))
    pen.poly(HULL_LIGHT, (3.6, 27), (38, 27), (38, 30.4), (3.6, 30.4))
    pen.poly(HULL, (39.6, 13), (49, 13), (52, 26), (60.4, 28), (60.4, 43), (39.6, 43))
    pen.poly(HULL_LIGHT, (39, 11.4), (50, 11.4), (50.6, 14.6), (39, 14.6))
    pen.poly(GLASS, (42, 17), (48, 17), (50.4, 26), (42, 26))
    pen.poly(HULL_DARK, (3.6, 38.6), (60.4, 38.6), (60.4, 43), (3.6, 43))
    _wheel(pen, 14, 42.4, 7.8)
    _wheel(pen, 50, 42.4, 7.8)
    return pen.outlined()


def _car(pen):
    """A six-wheeled armoured car without its wheels: sloping plates, a small round turret and the aerial on a frame."""
    for x in (14, 27, 40):
        pen.limb(INK, 1.1, (x, 28), (x, 12))
    pen.limb(INK, 1.7, (10, 12), (45, 12))
    pen.limb(STEEL, 2.2, (36, 23.4), (53, 22.6))
    pen.poly(HULL_DARK, (22, 28), (23.6, 18.6), (35, 18.6), (38.4, 28))
    pen.poly(HULL, (23.2, 21), (23.6, 18.6), (35, 18.6), (38.4, 28), (30, 28))
    pen.poly(HULL_LIGHT, (23.6, 18.6), (35, 18.6), (35.8, 20.8), (23.3, 20.8))
    pen.poly(HULL, (3.6, 34), (12, 26.6), (42, 26.6), (60, 34.4), (56, 41.6), (8, 41.6))
    pen.poly(HULL_LIGHT, (3.6, 34), (12, 26.6), (42, 26.6), (60, 34.4), (42, 30), (12, 30))
    pen.poly(HULL_DARK, (3.6, 34), (60, 34.4), (56, 41.6), (8, 41.6))
    pen.poly(HULL, (5.6, 34), (58, 34.4), (55.6, 38.6), (8, 38.6))
    pen.limb(INK, 1.5, (43.6, 32), (48, 33))


def armoured_car(paint=False):
    """An armoured car: three open wheels where a tank has its tracks, and the frame of its aerial over the hull."""
    pen = Pen(paint)
    _car(pen)
    for x in (11.6, 25, 50):
        _wheel(pen, x, 43.4, 6.9)
    return pen.outlined()


def armoured_car_small():
    """The same with fewer and larger parts, for the small counter."""
    pen = Pen()
    pen.limb(INK, 2.4, (13, 24), (13, 9))
    pen.limb(INK, 2.4, (40, 24), (40, 9))
    pen.limb(INK, 3, (9, 9), (44, 9))
    pen.limb(STEEL, 4, (36, 20.4), (57, 19.4))
    pen.poly(HULL_DARK, (18, 26), (20, 14.6), (35, 14.6), (39, 26))
    pen.poly(HULL, (3.6, 32), (12, 23.6), (43, 23.6), (60.4, 32), (56, 41), (8, 41))
    pen.poly(HULL_LIGHT, (3.6, 32), (12, 23.6), (43, 23.6), (60.4, 32), (43, 28.4), (12, 28.4))
    _wheel(pen, 15.6, 41, 9.4)
    _wheel(pen, 48.6, 41, 9.4)
    return pen.outlined()


def eye():
    """The sign on scouts among the enemy: an eye on a disc."""
    pen = Pen()
    pen.oval(INK, 32, 28, 26)
    pen.oval(PAPER, 32, 28, 23.6)
    lid = [(32 + math.cos(a) * 19, 28 + math.sin(a) * abs(math.sin(a)) ** 0.3 * 11) for a in (math.tau * i / 60 for i in range(60))]
    pen.poly(INK, *lid)
    pen.poly((255, 255, 255), *[(32 + (x - 32) * 0.82, 28 + (y - 28) * 0.74) for x, y in lid])
    pen.oval(INK, 32, 28, 6.6)
    pen.oval((255, 255, 255), 34, 26, 1.9)
    return pen.image


def smoke():
    """A billow, light so the game can tint it."""
    pen = Pen()
    lobes = ((32, 30, 13), (22, 33, 9), (42, 33, 9.5), (27, 22, 9.5), (38, 21, 9), (33, 38, 9))
    for x, y, r in lobes:
        pen.oval((120, 112, 100), x, y, r + 0.9)
    for x, y, r in lobes:
        pen.oval((206, 198, 182), x, y, r)
    for x, y, r in lobes:
        pen.oval((236, 229, 214), x - r * 0.15, y - r * 0.2, r * 0.72)
    image = pen.image
    soft = image.getchannel("A").filter(ImageFilter.GaussianBlur(1.6 * pen.k))
    image.putalpha(ImageChops.darker(soft, image.getchannel("A")))
    return image


def burst():
    """A muzzle flash or shell burst: a jagged star, white hot in the middle."""
    pen = Pen()
    rng = random.Random(1)
    spikes = [(math.tau * i / 22, (1.0 if i % 2 == 0 else 0.52) * rng.uniform(0.82, 1.0)) for i in range(22)]
    for colour, r in (((150, 48, 20), 25), ((236, 120, 32), 22.5), ((255, 206, 84), 16.5), ((255, 250, 226), 9.5)):
        pen.poly(colour, *[(32 + math.cos(a) * r * f, 28 + math.sin(a) * r * f) for a, f in spikes])
    return pen.image


def badge():
    pen = Pen()
    pen.oval(INK, 32, 28, 26)
    pen.oval(PAPER, 32, 28, 23.6)
    return pen.image


def white():
    """Solid in the middle, where the game takes it from for plates and bars."""
    pen = Pen()
    pen.poly((255, 255, 255), (16, 12), (48, 12), (48, 44), (16, 44))
    return pen.image


def build():
    size = (CELL[0] * SCALE, CELL[1] * SCALE)
    atlas = Image.new("RGBA", (size[0] * COLUMNS, size[1] * -(-len(CELLS) // COLUMNS)))
    for i, name in enumerate(CELLS):
        row, column = divmod(i, COLUMNS)
        shape, painted, _ = name.partition("_paint")
        image = globals()[shape](paint=True) if painted else globals()[shape]()
        atlas.paste(image.resize(size, Image.Resampling.BOX), (column * size[0], row * size[1]))
    return atlas


if __name__ == "__main__":
    build().save(ATLAS_PNG, optimize=True)
