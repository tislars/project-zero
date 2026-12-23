"""Draw the sheet under the country colours: old paper with hills, height lines, rivers, towns and the sea floor (ADR-045).

Everything is drawn once at build time; the game only tints the sheet and draws borders on it. Sizes are in map pixels.
"""

from pathlib import Path

import geopandas as gpd
import numpy as np
import pyproj
import rasterio
from rasterio import features, transform, warp
from scipy import ndimage

MAP_CRS = "ESRI:54003"  # as in build_map
SMOOTH = 2  # shapes are drawn this much larger, then scaled down

PAPER = np.array([0.735, 0.665, 0.51])
SEA_PAPER = PAPER * [0.60, 0.66, 0.63]
OUTSIDE = np.array([0.66, 0.64, 0.60])  # what is left of the paper's light in countries outside the game
INK = np.array([0.16, 0.12, 0.08])
CONTOUR = np.array([0.40, 0.24, 0.12])
WOODS = np.array([0.24, 0.27, 0.16])
TOWNS = np.array([0.22, 0.10, 0.07])
WATER = np.array([0.17, 0.25, 0.29])
SEA_LINE = np.array([0.16, 0.22, 0.24])
AGE = np.array([0.96, 0.90, 0.80])  # the yellowed varnish over it all

LIGHT = np.array([-0.55, -0.6, 0.58])  # from the north-west, as on most maps
# Hills at three sizes: how far to blur the heights, how steep to make them look, and their share of the shade.
HILLS = ((0, 0.0125, 0.5), (3, 0.028, 0.3), (9, 0.05, 0.2))
CONTOUR_STEP = 250.0  # metres
FOLDS = (620, 700)  # between the creases of the folded map, down and across
SEA_LINES = 5.0  # between the lines along the coast
SEA_LINES_REACH = 20.0
DEEPEST = 3500.0
WOODED = {"forest": 1.0, "mountains": 0.5, "hills": 0.42}  # how much of a province is wood; other terrains have the rest
WOODED_ELSE = 0.16
RIVER_WIDTHS = ((3, 3.0), (5, 2.4), (7, 1.5), (99, 1.0))  # up to this Natural Earth rank, this wide


def to_map_y(latitude: float) -> float:
    return pyproj.Transformer.from_crs("EPSG:4326", MAP_CRS, always_xy=True).transform(0, latitude)[1]


def heights(files: list, extent: tuple, shape: tuple) -> np.ndarray:
    """Metres above the sea, below it negative, on the map's grid."""
    result = np.full(shape, np.nan, dtype=np.float32)
    grid = transform.from_bounds(*extent, shape[1], shape[0])
    for file in files:
        with rasterio.open(file) as source:
            part = np.full(shape, np.nan, dtype=np.float32)
            warp.reproject(rasterio.band(source, 1), part, src_crs="EPSG:4326", dst_transform=grid, dst_crs=MAP_CRS, dst_nodata=np.nan,
                           resampling=warp.Resampling.bilinear)
        result = np.where(np.isnan(result), part, result)
    missing = np.isnan(result)
    if missing.mean() > 0.01:
        raise ValueError(f"no height for {missing.mean():.0%} of the map")
    if missing.any():  # hairlines where two files meet
        nearest = ndimage.distance_transform_edt(missing, return_distances=False, return_indices=True)
        result = result[tuple(nearest)]
    return result


def draw(shapes: list, extent: tuple, shape: tuple) -> np.ndarray:
    """(geometry, strength) pairs as a picture from 0 to 1 with soft edges; the later one covers the earlier."""
    large = (shape[0] * SMOOTH, shape[1] * SMOOTH)
    if not shapes:
        return np.zeros(shape, dtype=np.float32)
    drawn = features.rasterize(shapes, out_shape=large, transform=transform.from_bounds(*extent, large[1], large[0]), dtype="float32")
    return drawn.reshape(shape[0], SMOOTH, shape[1], SMOOTH).mean(axis=(1, 3))


def hill_shade(height: np.ndarray) -> np.ndarray:
    """1 on flat ground, more on slopes towards the light and less on those away from it."""
    light = LIGHT / np.linalg.norm(LIGHT)
    result = np.zeros(height.shape, dtype=np.float32)
    for blur, steepness, share in HILLS:
        down, right = np.gradient(ndimage.gaussian_filter(height, blur) if blur else height)
        down, right = down * steepness, right * steepness
        result += share * ((-right * light[0] - down * light[1] + light[2]) / np.sqrt(right**2 + down**2 + 1) - light[2])
    return np.clip(1 + result * 1.9, 0, 2)


def height_lines(height: np.ndarray) -> np.ndarray:
    """A line about a pixel wide at every CONTOUR_STEP, except where the land is flat or low."""
    level = ndimage.gaussian_filter(height, 1.5) / CONTOUR_STEP
    down, right = np.gradient(level)
    slope = np.abs(down) + np.abs(right)
    off = np.abs(level - np.round(level))
    return np.where((slope > 0.004) & (level > 0.6), np.clip(1 - off / np.maximum(slope, 1e-6), 0, 1), 0)


def noise(shape: tuple, sizes: tuple, seed: int) -> np.ndarray:
    """Clouds of the given (cell size, weight) pairs, with mean 0 and spread 1."""
    rng = np.random.default_rng(seed)
    result = np.zeros(shape, dtype=np.float32)
    for cell, weight in sizes:
        dots = rng.random((shape[0] // cell + 3, shape[1] // cell + 3), dtype=np.float32)
        result += weight * ndimage.zoom(dots, cell, order=3)[:shape[0], :shape[1]]
    return (result - result.mean()) / result.std()


def woods(ids: np.ndarray, records: list) -> np.ndarray:
    """Patches of wood, 0 to 1. They follow the terrain of the game's provinces, so the map shows what counts in battle."""
    share = np.full(int(ids.max()) + 1, WOODED_ELSE, dtype=np.float32)
    for record in records:
        share[record["id"]] = WOODED.get(record["terrain"], WOODED_ELSE)
    density = ndimage.gaussian_filter(share[ids], 14)
    patches = noise(ids.shape, ((60, 0.4), (22, 0.35), (8, 0.25)), 4)
    return np.clip((density * 2.3 - 1.15 + patches * 0.55) * 2.2 + 0.5, 0, 1)


def paint(ids: np.ndarray, land: np.ndarray, height: np.ndarray, water: np.ndarray, towns: np.ndarray, woods: np.ndarray) -> np.ndarray:
    """The sheet in 8-bit colour, padded to a multiple of 4 pixels: the GPU compresses it in blocks of 4 by 4."""
    clouds = noise(ids.shape, ((90, 0.45), (23, 0.35), (6, 0.2)), 7)
    sheet = np.ones(ids.shape + (3,), dtype=np.float32) * (0.97 + 0.03 * np.clip(clouds, -2.5, 2.5))[..., None]

    for axis, apart in enumerate(FOLDS):
        away = np.abs(np.arange(ids.shape[axis]) % apart - apart / 2)
        sheet *= np.expand_dims(1 - 0.1 * np.exp(-(away**2) / 14), (1 - axis, 2)).astype(np.float32)

    def cover(colour: np.ndarray, share: np.ndarray) -> None:
        sheet[...] += (colour - sheet) * share[..., None]

    shade = hill_shade(np.maximum(height, 0))
    dry = land & (water < 0.4)
    sheet *= np.where(land[..., None], PAPER, SEA_PAPER)
    sheet[land & (ids == 0)] *= OUTSIDE
    cover(INK, np.where(land, np.clip((1 - shade) * 0.75, 0, 0.7), 0))
    sheet *= np.where(land, 1 + np.clip(shade - 1, 0, 0.3) * 0.5, 1)[..., None]
    cover(CONTOUR, height_lines(height) * land * 0.35)
    cover(WOODS, woods * dry * (height < 1900) * (towns < 0.5) * 0.38)
    cover(TOWNS, towns * land * 0.55)
    cover(WATER, water * land * 0.8)

    depth = np.sqrt(np.clip(-height / DEEPEST, 0, 1))
    from_coast = ndimage.distance_transform_edt(~land)
    waves = np.clip(1 - np.abs(from_coast / SEA_LINES % 1 - 0.5) * 4, 0, 1) * np.clip(1 - from_coast / SEA_LINES_REACH, 0, 1)
    sheet *= np.where(land, 1, 1 - 0.28 * depth)[..., None]
    cover(SEA_LINE, np.where(land, 0, waves * 0.45))
    # The game draws the coast of the countries in it, as sharp as the screen allows.
    outside = land & (ndimage.maximum_filter(ids, 5) == 0)
    cover(INK, (outside & ~ndimage.binary_erosion(land, border_value=1)) * 0.7)
    sheet *= AGE
    pad = [(0, -n % 4) for n in ids.shape] + [(0, 0)]
    return np.pad(np.round(np.clip(sheet, 0, 1) * 255).astype(np.uint8), pad, mode="edge")


def shapes(file: Path, extent: tuple) -> gpd.GeoDataFrame:
    """A Natural Earth layer in map metres, cut to the map."""
    layer = gpd.read_file(f"zip://{file}", bbox=pyproj.Transformer.from_crs(MAP_CRS, "EPSG:4326", always_xy=True).transform_bounds(*extent))
    return layer.to_crs(MAP_CRS)


def build(ids: np.ndarray, records: list, extent: tuple, files: dict) -> np.ndarray:
    """files: the paths of the Natural Earth layers (land, lakes, towns, rivers: a list) and of the heights (a list)."""
    pixel = (extent[2] - extent[0]) / ids.shape[1]
    rivers = []
    for file in files["rivers"]:
        for river in shapes(file, extent).itertuples():
            if river.geometry is not None:
                width = next(w for rank, w in RIVER_WIDTHS if river.scalerank <= rank)
                rivers.append((river.geometry.buffer(width * pixel / 2), 1.0 if river.scalerank <= 7 else 0.65))
    rivers.sort(key=lambda r: r[1])
    lakes = [(g, 1.0) for g in shapes(files["lakes"], extent).geometry]
    land = draw([(g, 1.0) for g in shapes(files["land"], extent).geometry], extent, ids.shape) > 0.5
    return paint(
        ids=ids, land=land | (ids > 0), height=heights(files["heights"], extent, ids.shape), water=draw(rivers + lakes, extent, ids.shape),
        towns=draw([(g, 1.0) for g in shapes(files["towns"], extent).geometry], extent, ids.shape), woods=woods(ids, records),
    )
