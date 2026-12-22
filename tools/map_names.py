"""Places the names of provinces and countries on the map (ADR-040): straight, turned along the shape, as large as fits."""

import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter, ImageFont

FONT_FILE = Path(__file__).resolve().parent.parent / "game" / "fonts" / "CabinCondensed-SemiBold.ttf"
EM = 1000
# Degrees, clockwise on the screen, level first; within a quarter turn, so never upside down.
ANGLES = sorted(range(-80, 81, 5), key=abs)
SLANT_COST = 0.4  # the share of its size that a name at 90 degrees counts for less than a level one
PROVINCE_SIZES = (10, 30)  # font size in map pixels
COUNTRY_SIZES = (10, 260)
MARGIN = 2  # map pixels between the letters and a border
# Where a counter stands around a province's unit point at the zoom where names appear: left, up, right, down in map pixels.
UNIT_BOX = (22, 32, 22, 20)
UNIT_COST = 0.7  # a name goes beside the units if it keeps this share of its size
WORK_SIDE = 400  # larger shapes are shrunk to this many pixels first

_font = ImageFont.truetype(FONT_FILE, EM)


def ink_box(text: str) -> tuple:
    """Left, top, right and bottom of the letters around the start of the baseline, for font size 1."""
    return tuple(v / EM for v in _font.getbbox(text, anchor="ls"))


def missing_letters(text: str) -> set:
    unknown = _font.getmask("\uffff")
    return {c for c in set(text) - {" "} if bytes(_font.getmask(c)) == bytes(unknown)}


def fit(mask: np.ndarray, text: str, smallest: float, largest: float, unit_point: tuple | None = None) -> dict:
    """The name's baseline start `at` in pixels of the mask, its angle in degrees clockwise and its font size."""
    free = _fit(mask, text, smallest, largest)
    if unit_point is None:
        return free[1]
    x, y = (int(v) for v in unit_point)
    left, up, right, down = UNIT_BOX
    beside = mask.copy()
    beside[max(y - up, 0):y + down, max(x - left, 0):x + right] = False
    if not beside.any():
        return free[1]
    clear = _fit(beside, text, smallest, largest)
    return clear[1] if clear[0] >= UNIT_COST * free[0] else free[1]


def _fit(mask: np.ndarray, text: str, smallest: float, largest: float) -> tuple:
    """(score, label); the score is negative if even the smallest size doesn't fit: then the angle that covers most wins."""
    rows, cols = np.flatnonzero(mask.any(axis=1)), np.flatnonzero(mask.any(axis=0))
    corner = np.array([cols[0], rows[0]])
    shape = np.pad(mask[rows[0]:rows[-1] + 1, cols[0]:cols[-1] + 1], MARGIN + 1)
    corner = corner - MARGIN - 1
    step = max(1, math.ceil(max(shape.shape) / WORK_SIDE))
    image = Image.fromarray(shape.astype(np.uint8) * 255).filter(ImageFilter.MinFilter(2 * MARGIN + 1))
    small = np.array(image)[step // 2::step, step // 2::step] > 0
    if not small.any():
        small = shape[step // 2::step, step // 2::step]
    left, top, right, bottom = (v / step for v in ink_box(text))
    ys, xs = np.nonzero(small)
    heart = np.array([xs.mean(), ys.mean()]) + 0.5
    best = None
    for angle in ANGLES:
        worth = 1 - SLANT_COST * abs(angle) / 90
        if best and largest * worth <= best[0]:
            break
        turned, to_map = _turn(small, angle, (right - left) * smallest)
        filled = np.pad(turned.astype(np.int32).cumsum(axis=0).cumsum(axis=1), ((1, 0), (1, 0)))
        size, outside, spots = _largest(filled, right - left, bottom - top, smallest, largest)
        score = size * worth if size else -outside
        if best and score <= best[0]:
            continue
        width, height = (right - left) * (size or smallest), (bottom - top) * (size or smallest)
        centres = to_map(spots + np.array([math.ceil(width), math.ceil(height)]) / 2)
        centre = centres[np.argmin(np.hypot(*(centres - heart).T))]
        a = math.radians(angle)
        off = np.array([(left + right) / 2, (top + bottom) / 2]) * (size or smallest)
        start = centre - [off[0] * math.cos(a) - off[1] * math.sin(a), off[0] * math.sin(a) + off[1] * math.cos(a)]
        at = start * step + corner
        best = (score, {"at": [round(float(v), 1) for v in at], "angle": angle, "size": size or smallest})
    return best


def _turn(shape: np.ndarray, angle: float, room: float) -> tuple:
    """The shape turned so that text at `angle` is level, with `room` around it, and the way back for points."""
    side = math.ceil(math.hypot(*shape.shape) + 2 * room) + 2
    a = math.radians(angle)
    cos, sin = math.cos(a), math.sin(a)
    middle = np.array([shape.shape[1], shape.shape[0]]) / 2
    back = np.array([[cos, -sin], [sin, cos]])
    shift = middle - back @ np.array([side / 2, side / 2])
    image = Image.fromarray(shape.astype(np.uint8) * 255)
    turned = image.transform((side, side), Image.Transform.AFFINE, (cos, -sin, shift[0], sin, cos, shift[1]), Image.Resampling.NEAREST)
    return np.array(turned) > 0, lambda points: points @ back.T + shift


def _largest(filled: np.ndarray, width: float, height: float, smallest: float, largest: float) -> tuple:
    """The largest whole font size whose box fits inside, the share of the box outside, and the top left corners where
    it fits; size 0 and the corners that cover the most when none does. `filled` holds the running sums of the shape."""
    def inside(size: float) -> tuple:
        w, h = math.ceil(width * size), math.ceil(height * size)
        if w >= filled.shape[1] or h >= filled.shape[0]:
            return np.zeros((1, 1)), w * h
        return filled[h:, w:] - filled[:-h, w:] - filled[h:, :-w] + filled[:-h, :-w], w * h

    low, high = smallest - 1, largest
    while low < high:
        size = math.ceil((low + high) / 2)
        covered, area = inside(size)
        if covered.max() >= area:
            low = size
        else:
            high = size - 1
    covered, area = inside(max(low, smallest))
    rows, cols = np.nonzero(covered == covered.max())
    return (low if low >= smallest else 0), 1 - covered.max() / area, np.column_stack([cols, rows])


def add_labels(records: list, countries: list, ids: np.ndarray) -> None:
    """Gives every province and country its label. A country covers its 1939 provinces (ADR-012)."""
    if missing := missing_letters("".join(r["name"] + r["name"].upper() for r in records + countries)):
        raise ValueError(f"{FONT_FILE.name} has no {' '.join(sorted(missing))}")
    order = np.argsort(ids, axis=None, kind="stable")
    ends = np.bincount(ids.ravel()).cumsum()
    owned = {}
    for record in records:
        pixels = order[ends[record["id"] - 1]:ends[record["id"]]]
        owned.setdefault(record["country_1939"], []).append(pixels)
        point = record["city"]["position"] if record["city"] else record["centroid"]
        record["label"] = fit(_mask(ids.shape, pixels), record["name"], *PROVINCE_SIZES, point)
    for country in countries:
        pixels = np.concatenate(owned[country["tag"]])
        country["label"] = fit(_mask(ids.shape, pixels), country["name"].upper(), *COUNTRY_SIZES)


def _mask(shape: tuple, pixels: np.ndarray) -> np.ndarray:
    mask = np.zeros(shape, dtype=bool)
    mask.flat[pixels] = True
    return mask
