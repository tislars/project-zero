"""Build the province map data from Natural Earth admin-1."""

import argparse
import hashlib
import json
import logging
import urllib.request
from pathlib import Path

import geopandas as gpd
import numpy as np
import pandas as pd
import pyproj
import yaml
from PIL import Image
from rasterio import features, transform
import shapely
import shapely.geometry
from shapely.geometry import MultiPolygon, box
from shapely.ops import nearest_points, polylabel

import ground
import map_names
import town_art

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
REGIONS_FILE = ROOT / "data" / "regions.yaml"
OVERRIDES_FILE = ROOT / "data" / "overrides.yaml"
COUNTRIES_FILE = ROOT / "data" / "countries.yaml"
ADMIN1_FILE = "ne_10m_admin_1_states_provinces.zip"
ADMIN1_URL = f"https://naciscdn.org/naturalearth/10m/cultural/{ADMIN1_FILE}"
# Natural Earth 5.1.1. A new release can change provinces and their IDs, so bump this on purpose only.
ADMIN1_SHA256 = "efc59726337323058f9446210adc96673179cd344e053666ee3d28cb58ba2b05"
CITIES_FILE = "ne_10m_populated_places.zip"
CITIES_URL = f"https://naciscdn.org/naturalearth/10m/cultural/{CITIES_FILE}"
CITIES_SHA256 = "cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b"
# What the map's sheet of paper is drawn from (ADR-049): Natural Earth layers, and NOAA's ETOPO 2022 for the heights.
SHEET_URL = "https://naciscdn.org/naturalearth/10m/{folder}/{file}"
SHEET_LAYERS = (  # layer, folder, file, checksum
    ("land", "physical", "ne_10m_land.zip", "e547d749445eaa0964aba76738090ec88f5e63c4585122170f98c67a7ea922dc"),
    ("lakes", "physical", "ne_10m_lakes.zip", "0803a06f9c3cb4671d89b68c48b142aad9366ba40f665245e12a913fbc61722a"),
    ("towns", "cultural", "ne_10m_urban_areas.zip", "2c593114e954ce1adb297ddee5465f05d9e81fa0a26deb13f8500d58a00d7051"),
    ("rivers", "physical", "ne_10m_rivers_lake_centerlines.zip", "ded71b01870855ccfe19b51f2ec14c9bb48fae23c0e9f3c11974d426433b5c38"),
    ("rivers", "physical", "ne_10m_rivers_europe.zip", "c730ccb4cbe21c1f03d006de4032a0dc69ade342de941d10aa1facab59019dbf"),
)
HEIGHTS_URL = "https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/{file}"
HEIGHTS = {  # 15 by 15 degrees each, named after their north-west corner
    "ETOPO_2022_v1_15s_N45E000_surface.tif": "86f7ba59e904807fee7e035ada1ad8e761fd89d658574e91efa9e0e727f8d5d0",
    "ETOPO_2022_v1_15s_N45E015_surface.tif": "b4983c653eeb75a5a88d0dd5887192f3416aefa211e147e17a0298404cf2d5ea",
    "ETOPO_2022_v1_15s_N45W015_surface.tif": "4accf0190b62f20c2adc1bf29bd4ee98ddd1be885745276f2476b0d941e0d195",
    "ETOPO_2022_v1_15s_N60E000_surface.tif": "d69dbf93dcf2f11fb008a57223da41092921ea2f81ef6eeb1807d50609586557",
    "ETOPO_2022_v1_15s_N60E015_surface.tif": "70f4cc2bb28724db6616182f449ac33b649cc137539d6913a78b8128b4c4eb9c",
    "ETOPO_2022_v1_15s_N60W015_surface.tif": "195d7c9235fe4ffe3eb6271a0b3d25ad4ebc2be17b33ee8e76ce8d67fa8f41dc",
    "ETOPO_2022_v1_15s_N75E000_surface.tif": "c1bfb120e78d83f06d68cb6464fac4e23af02a7113d6e9f94dfe2a32db133e22",
    "ETOPO_2022_v1_15s_N75E015_surface.tif": "7edeb128b4f56a317d80e6918aa07e0fff3b9b29b0a1b6c8389061a854ae979d",
    "ETOPO_2022_v1_15s_N75W015_surface.tif": "0dc9885aaea2bb63a50ec26bbb9f14f8fb7081b5ef8d9a831450f818f667cfce",
}
MAP_CRS = "ESRI:54003"  # Miller cylindrical, ADR-008
KM_CRS = "EPSG:3035"  # ETRS89 Lambert Azimuthal Equal-Area: distances within a few percent across Europe (ADR-015)
AREA_CRS = "ESRI:54009"  # Mollweide, equal-area: province sizes are balanced in this CRS (#33)
MERGE_BELOW = 0.5  # a province under this share of the target area merges into a neighbour
SPLIT_ABOVE = 1.5  # a province over this share of the target area is split
SPLIT_SAMPLES = 4000  # grid points per split province for the equal-area partition
SPLIT_ROUNDS = 40
SPLIT_CELL_M = 250  # resolution of the wavy split borders, finer than a map pixel (~550 m)
# Deterministic wobble for split borders, summed per axis: (amplitude, wavelength) as shares of a piece's width,
# then direction in degrees and phase. For 7,000 km² pieces the largest wave is ~7 km high and ~45 km long.
SPLIT_WAVES = ((0.08, 0.55, 20, 0.3), (0.035, 0.2, 110, 1.9), (0.015, 0.07, 60, 4.1), (0.006, 0.03, 150, 2.7))
BIG_CITY_POP = 1_000_000  # a merged province containing a city this big is named after it
PROVINCES_PNG = ROOT / "game" / "data" / "provinces.png"
PROVINCES_JSON = ROOT / "game" / "data" / "provinces.json"
COUNTRIES_JSON = ROOT / "game" / "data" / "countries.json"
SCENARIO_FILE = ROOT / "data" / "scenario_1939.yaml"
UNITS_FILE = ROOT / "data" / "units.yaml"
UNITS_JSON = ROOT / "game" / "data" / "units.json"
RESOURCES = ("manpower", "steel", "oil")
TARGETS = ("soft", "armoured")
SCENARIO_JSON = ROOT / "game" / "data" / "scenario_1939.json"
# Kind of objective -> the field that says what it is about, and whether it is judged on a date.
OBJECTIVES = {
    "take": {"field": "places", "dated": False},
    "take_from_attacker": {"field": None, "dated": False},
    "hold": {"field": "places", "dated": True},
    "own": {"field": "count", "dated": True},
    "lose": {"field": "count", "dated": True},
    "stands": {"field": "country", "dated": True},
}
PREVIEW_PNG = ROOT / "out" / "preview.png"
TOWN_PNG = ROOT / "game" / "data" / "town.png"
GROUND_WEBP = ROOT / "game" / "data" / "ground.webp"
TERRAIN_PREVIEW_PNG = ROOT / "out" / "terrain.png"
SEA_COLOUR = (46, 66, 82)
DEFAULT_WIDTH = 4096
MIN_PIXELS = 50
EXTENT_MARGIN = 0.01
NEIGHBOUR_BUFFER_M = 1000  # Miller metres, about 600 m on the ground at 52°N; bridges rivers and slivers

log = logging.getLogger("build_map")


def load_regions(path: Path) -> dict:
    data = yaml.safe_load(Path(path).read_text())
    west, south, east, north = data["bounds"]
    if not (west < east and south < north):
        raise ValueError(f"bounds must be [west, south, east, north], got {data['bounds']}")
    return {
        "countries": list(data["countries"]),
        "bounds": (west, south, east, north),
        "province_area_km2": data.get("province_area_km2"),
    }


def download(url: str, target: Path) -> None:
    partial = target.with_suffix(".part")
    urllib.request.urlretrieve(url, partial)
    partial.rename(target)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def ensure_admin1(raw_dir: Path) -> Path:
    return ensure_download(Path(raw_dir) / ADMIN1_FILE, ADMIN1_URL, ADMIN1_SHA256)


def ensure_cities(raw_dir: Path) -> Path:
    return ensure_download(Path(raw_dir) / CITIES_FILE, CITIES_URL, CITIES_SHA256)


def ensure_sheet(raw_dir: Path) -> dict:
    """The files that ground.build draws from."""
    files = {"rivers": [], "heights": [ensure_download(Path(raw_dir) / file, HEIGHTS_URL.format(file=file), checksum) for file, checksum in HEIGHTS.items()]}
    for layer, folder, file, checksum in SHEET_LAYERS:
        path = ensure_download(Path(raw_dir) / file, SHEET_URL.format(folder=folder, file=file), checksum)
        if layer == "rivers":
            files["rivers"].append(path)
        else:
            files[layer] = path
    return files


def ensure_download(target: Path, url: str, checksum: str) -> Path:
    if target.exists():
        if sha256(target) != checksum:
            raise ValueError(f"{target} does not match the pinned checksum; delete it to download again")
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    log.info("Downloading %s", url)
    download(url, target)
    if sha256(target) != checksum:
        target.unlink()
        raise ValueError(f"{url} does not match the pinned checksum; there may be a new release")
    return target


def english_names(gdf: gpd.GeoDataFrame, overrides: dict) -> gpd.GeoDataFrame:
    """Natural Earth's English names, without the " Voivodeship" suffix; overrides.yaml fixes the odd wrong one."""
    names = gdf["name_en"].fillna(gdf["name"]).str.removesuffix(" Voivodeship")
    return gdf.assign(name=[overrides.get(code, name) for code, name in zip(gdf["adm1_code"], names)])


def prepare_cities(raw: gpd.GeoDataFrame) -> gpd.GeoDataFrame:
    """Natural Earth populated places with lower-case columns and English names."""
    cities = raw.rename(columns={c: c.lower() for c in raw.columns if c != "geometry"})
    return cities.assign(name=cities["name_en"].fillna(cities["name"]))


def load_places(places: dict) -> gpd.GeoDataFrame:
    """Hand-listed places from overrides.yaml ({name: [longitude, latitude]}), in the listed order."""
    return gpd.GeoDataFrame({"name": list(places)}, geometry=[shapely.Point(p) for p in places.values()], crs="EPSG:4326")


def filter_provinces(gdf: gpd.GeoDataFrame, countries: list, bounds: tuple) -> gpd.GeoDataFrame:
    west, south, east, north = bounds
    points = gdf.geometry.representative_point()
    inside = points.x.between(west, east) & points.y.between(south, north)
    return gdf[gdf["iso_a2"].isin(countries) & inside].reset_index(drop=True)


def merge_small(gdf: gpd.GeoDataFrame, target_m2: float) -> tuple:
    """Merges provinces under MERGE_BELOW × target into the smallest neighbour of the same country,
    or the nearest one for islands, smallest first. Returns the provinces and {absorbed code: survivor}."""
    gdf = gdf.reset_index(drop=True).copy()
    aliases = {}
    while True:
        areas = gdf.geometry.area
        pair = None
        for i in sorted(gdf.index[areas < MERGE_BELOW * target_m2], key=lambda i: (areas[i], gdf.at[i, "adm1_code"])):
            same = gdf[(gdf["iso_a2"] == gdf.at[i, "iso_a2"]) & (gdf.index != i)]
            if same.empty:
                continue
            distance = same.distance(gdf.geometry[i])
            pool = same[distance <= max(distance.min(), NEIGHBOUR_BUFFER_M)].index
            pair = (i, min(pool, key=lambda j: (areas[j], gdf.at[j, "adm1_code"])))
            break
        if pair is None:
            return gdf, aliases
        absorbed, survivor = sorted(pair, key=lambda k: (areas[k], gdf.at[k, "adm1_code"]))
        gdf.at[survivor, "geometry"] = gdf.geometry[survivor].union(gdf.geometry[absorbed])
        gone, kept = gdf.at[absorbed, "adm1_code"], gdf.at[survivor, "adm1_code"]
        aliases = {code: kept if into == gone else into for code, into in aliases.items()} | {gone: kept}
        gdf = gdf.drop(index=absorbed).reset_index(drop=True)


def name_after_big_cities(gdf: gpd.GeoDataFrame, cities: gpd.GeoDataFrame, survivors: set) -> gpd.GeoDataFrame:
    """Renames merged provinces after the largest city inside, if it has BIG_CITY_POP people or more."""
    big = cities[cities["pop_max"] >= BIG_CITY_POP].sort_values(["pop_max", "name"], ascending=[False, True])
    gdf = gdf.copy()
    for i in gdf.index[gdf["adm1_code"].isin(survivors)]:
        inside = big[big.within(gdf.geometry[i])]
        if not inside.empty:
            gdf.at[i, "name"] = inside["name"].iloc[0]
    return gdf


def split_large(gdf: gpd.GeoDataFrame, cities: gpd.GeoDataFrame, target_m2: float, places: gpd.GeoDataFrame | None = None) -> tuple:
    """Splits provinces over SPLIT_ABOVE × target into round(area / target) pieces of about equal area, each named
    after its largest city, else the first of places inside it, else numbered (check_names rejects those).
    Returns the provinces and {split code: piece codes}."""
    rows, pieces = [], {}
    for row in gdf.to_dict("records"):
        count = round(row["geometry"].area / target_m2)
        if row["geometry"].area <= SPLIT_ABOVE * target_m2 or count < 2:
            rows.append(row)
            continue
        inside = cities[cities.within(row["geometry"])].sort_values(["pop_max", "name"], ascending=[False, True])
        mainland = max(getattr(row["geometry"], "geoms", [row["geometry"]]), key=lambda g: g.area)
        parts = partition(mainland, count, inside[inside.within(mainland)].geometry)
        parts = add_islands(parts, row["geometry"].difference(mainland))
        codes = []
        for n, part in enumerate(parts, start=1):
            local = inside[inside.within(part)]
            if local.empty and places is not None:
                local = places[places.within(part)]
            code = f"{row['adm1_code']}-{n}"
            name = local["name"].iloc[0] if not local.empty else f"{row['name']} {n}"
            rows.append(row | {"adm1_code": code, "name": name, "geometry": part})
            codes.append(code)
        pieces[row["adm1_code"]] = codes
    return gpd.GeoDataFrame(rows, geometry="geometry", crs=gdf.crs), pieces


def check_names(gdf: gpd.GeoDataFrame) -> None:
    """Every province needs its own name, and a split piece a real one instead of a number."""
    bad = gdf[gdf["name"].str.contains(r" \d+$") | gdf["name"].duplicated(keep=False)]
    if bad.empty:
        return
    points = bad.representative_point().to_crs("EPSG:4326")
    listed = "\n".join(f"  {name} ({code}) near [{p.x:.2f}, {p.y:.2f}]" for name, code, p in zip(bad["name"], bad["adm1_code"], points))
    raise ValueError(f"provinces without a name of their own; add a place or a name to overrides.yaml:\n{listed}")


def partition(geometry, count: int, seeds: gpd.GeoSeries) -> list:
    """Cuts a polygon into `count` parts of about equal area: a centroidal Voronoi tessellation of grid points
    inside it, started from the largest cities. Parts are ordered north to south, then west to east."""
    west, south, east, north = geometry.bounds
    step = (geometry.area / SPLIT_SAMPLES) ** 0.5
    xs, ys = np.meshgrid(np.arange(west + step / 2, east, step), np.arange(south + step / 2, north, step))
    inside = shapely.contains_xy(geometry, xs, ys)
    points = np.column_stack([xs[inside], ys[inside]])
    centres = [np.array([p.x, p.y]) for p in seeds.iloc[:count]]
    if not centres:
        start = geometry.representative_point()
        centres = [points[np.argmin(np.hypot(*(points - [start.x, start.y]).T))]]
    while len(centres) < count:
        nearest = np.min([np.hypot(*(points - c).T) for c in centres], axis=0)
        centres.append(points[np.argmax(nearest)])
    centres = np.array(centres, dtype=float)
    for _ in range(SPLIT_ROUNDS):
        owner = np.argmin(np.linalg.norm(points[:, None, :] - centres[None, :, :], axis=2), axis=1)
        centres = np.array([points[owner == k].mean(axis=0) if (owner == k).any() else centres[k] for k in range(count)])
    parts = remove_pockets([p for p in (cell.intersection(geometry) for cell in wavy_cells(centres, geometry.bounds, (geometry.area / count) ** 0.5)) if not p.is_empty])
    return sorted(parts, key=lambda p: (-round(p.centroid.y), round(p.centroid.x)))


def wavy_cells(centres: np.ndarray, bounds: tuple, piece_width: float) -> list:
    """Nearest-centre regions covering bounds, with borders wobbled by SPLIT_WAVES so they look drawn, not ruled."""
    west, south, east, north = bounds
    cell = min(SPLIT_CELL_M, piece_width / 200)
    width, height = int(np.ceil((east - west) / cell)), int(np.ceil((north - south) / cell))
    xs, ys = np.meshgrid(west + (np.arange(width) + 0.5) * cell, north - (np.arange(height) + 0.5) * cell)
    wx, wy = xs.copy(), ys.copy()
    for share, length, direction, phase in SPLIT_WAVES:
        amplitude, wavelength = share * piece_width, length * piece_width
        dx, dy = np.cos(np.radians(direction)), np.sin(np.radians(direction))
        along = 2 * np.pi * (xs * dx + ys * dy) / wavelength
        across = 2 * np.pi * (-xs * dy + ys * dx) / wavelength
        wx += amplitude * np.sin(along + phase)
        wy += amplitude * np.sin(across + 2 * phase)
    owner = np.argmin([(wx - cx) ** 2 + (wy - cy) ** 2 for cx, cy in centres], axis=0).astype(np.int32)
    grid = transform.from_origin(west, north, cell, cell)
    shapes = {}
    for shape, k in features.shapes(owner, transform=grid):
        shapes.setdefault(int(k), []).append(shapely.geometry.shape(shape))
    return [shapely.union_all(shapes[k]) for k in sorted(shapes)]


def add_islands(parts: list, islands) -> list:
    """Gives every island to the nearest part."""
    parts = list(parts)
    for island in getattr(islands, "geoms", [islands]) if not islands.is_empty else []:
        nearest = min(range(len(parts)), key=lambda k: (parts[k].distance(island), k))
        parts[nearest] = parts[nearest].union(island)
    return parts


def remove_pockets(parts: list) -> list:
    """Moves every bit of a part that isn't its largest and borders another part to the part it shares
    the longest border with. Bits that border nothing (islands) stay."""
    parts = list(parts)
    for k in range(len(parts)):
        bits = sorted(getattr(parts[k], "geoms", [parts[k]]), key=lambda b: -b.area)
        for bit in bits[1:]:
            shared = {j: bit.boundary.intersection(parts[j].boundary).length for j in range(len(parts)) if j != k}
            best = max(shared, key=lambda j: (shared[j], -j), default=None)
            if best is not None and shared[best] > 0:
                parts[k] = parts[k].difference(bit)
                parts[best] = parts[best].union(bit)
    return parts


def _follow(code: str, aliases: dict) -> str:
    while code in aliases:
        code = aliases[code]
    return code


def _current(code: str, aliases: dict, pieces: dict) -> list:
    return sorted({_follow(c, aliases) for c in pieces.get(_follow(code, aliases), [_follow(code, aliases)])})


def resolve_code(code: str, other: str, gdf: gpd.GeoDataFrame, aliases: dict, pieces: dict) -> str:
    """The current province for an adm1_code from overrides.yaml after merging and splitting.
    A split province resolves to the piece nearest the other end of the link. Aliases may come from merges
    both before and after the split."""
    options = _current(code, aliases, pieces)
    if len(options) == 1:
        return options[0]
    geometry = gdf.set_index("adm1_code").geometry
    there = shapely.union_all([geometry[c] for c in _current(other, aliases, pieces)])
    return min(options, key=lambda c: (geometry[c].distance(there), c))


def current_pairs(pairs: list, gdf: gpd.GeoDataFrame, aliases: dict, pieces: dict) -> list:
    """Override pairs in current codes; pairs that merged into one province are dropped."""
    resolved = [(resolve_code(a, b, gdf, aliases, pieces), resolve_code(b, a, gdf, aliases, pieces)) for a, b in pairs]
    return [(a, b) for a, b in resolved if a != b]


def project(gdf: gpd.GeoDataFrame) -> gpd.GeoDataFrame:
    return gdf.to_crs(MAP_CRS)


def count_by_country(gdf: gpd.GeoDataFrame) -> dict:
    return dict(sorted(gdf["iso_a2"].value_counts().items()))


def assign_ids(gdf: gpd.GeoDataFrame) -> gpd.GeoDataFrame:
    """IDs 1..N in adm1_code order, so they only change when the source data does."""
    if not gdf["adm1_code"].is_unique:
        raise ValueError("adm1_code must be unique to give stable IDs")
    ordered = gdf.sort_values("adm1_code").reset_index(drop=True)
    return ordered.assign(id=np.arange(1, len(ordered) + 1, dtype=np.uint16))


def raster_extent(gdf: gpd.GeoDataFrame, bounds: tuple) -> tuple:
    """The provinces' extent, clipped to the region bounds, plus a small margin."""
    bw, bs, be, bn = gpd.GeoSeries([box(*bounds)], crs="EPSG:4326").to_crs(gdf.crs).total_bounds
    w, s, e, n = gdf.total_bounds
    w, s, e, n = max(w, bw), max(s, bs), min(e, be), min(n, bn)
    pad = EXTENT_MARGIN * max(e - w, n - s)
    return (w - pad, s - pad, e + pad, n + pad)


def raster_grid(extent: tuple, width: int) -> tuple:
    """The map-to-pixel transform and height for a raster `width` pixels wide."""
    west, south, east, north = extent
    height = round(width * (north - south) / (east - west))
    return transform.from_bounds(west, south, east, north, width, height), height


def rasterise(gdf: gpd.GeoDataFrame, extent: tuple, width: int) -> np.ndarray:
    grid, height = raster_grid(extent, width)
    return features.rasterize(
        zip(gdf.geometry, gdf["id"].astype(int)),
        out_shape=(height, width),
        transform=grid,
        fill=0,
        all_touched=False,
        dtype="uint16",
    )


def encode_ids(ids: np.ndarray) -> np.ndarray:
    """ID = R + G*256, B = 0 (CLAUDE.md)."""
    rgb = np.zeros((*ids.shape, 3), dtype=np.uint8)
    rgb[..., 0] = ids & 0xFF
    rgb[..., 1] = ids >> 8
    return rgb


def validate_raster(ids: np.ndarray, expected: list, min_pixels: int) -> None:
    values, counts = np.unique(ids, return_counts=True)
    pixels = dict(zip(values.tolist(), counts.tolist()))
    pixels.pop(0, None)
    missing = sorted(set(expected) - pixels.keys())
    if missing:
        raise ValueError(f"provinces missing from the raster: {missing}")
    unknown = sorted(pixels.keys() - set(expected))
    if unknown:
        raise ValueError(f"unknown IDs in the raster: {unknown}")
    for province, count in sorted(pixels.items()):
        if count < min_pixels:
            log.warning("province %d has %d pixels", province, count)


def compute_neighbours(gdf: gpd.GeoDataFrame, buffer: float) -> dict:
    """Provinces within `buffer` map units of each other are neighbours."""
    ids = gdf["id"].astype(int).tolist()
    neighbours = {province: set() for province in ids}
    left, right = gdf.sindex.query(gdf.geometry.buffer(buffer), predicate="intersects")
    for a, b in zip(left, right):
        if a != b:
            neighbours[ids[a]].add(ids[b])
            neighbours[ids[b]].add(ids[a])
    return {province: sorted(others) for province, others in neighbours.items()}


def link_ids(gdf: gpd.GeoDataFrame, pairs: list) -> list:
    id_by_code = dict(zip(gdf["adm1_code"], gdf["id"].astype(int)))
    for code in (code for pair in pairs for code in pair):
        if code not in id_by_code:
            raise ValueError(f"unknown adm1_code in overrides: {code}")
    return [(id_by_code[a], id_by_code[b]) for a, b in pairs]


def add_links(neighbours: dict, gdf: gpd.GeoDataFrame, links: list) -> None:
    for first, second in link_ids(gdf, links):
        neighbours[first] = sorted(set(neighbours[first]) | {second})
        neighbours[second] = sorted(set(neighbours[second]) | {first})


def sea_crossings(neighbours: dict, gdf: gpd.GeoDataFrame, links: list) -> dict:
    """Province ID -> {linked ID: the point halfway over the water}, for links too far apart to be in `neighbours`."""
    geometry = dict(zip(gdf["id"].astype(int), gdf.geometry))
    crossings = {}
    for first, second in link_ids(gdf, links):
        if second not in neighbours[first]:
            middle = shapely.geometry.LineString(nearest_points(geometry[first], geometry[second])).centroid
            crossings.setdefault(first, {})[second] = middle
            crossings.setdefault(second, {})[first] = middle
    return crossings


def remove_links(neighbours: dict, gdf: gpd.GeoDataFrame, unlinks: list) -> None:
    for (first, second), pair in zip(link_ids(gdf, unlinks), unlinks):
        if second not in neighbours[first]:
            raise ValueError(f"{pair} are not neighbours, so the unlink is stale")
        neighbours[first] = [p for p in neighbours[first] if p != second]
        neighbours[second] = [p for p in neighbours[second] if p != first]


def components(neighbours: dict) -> list:
    """Connected groups of provinces, largest first."""
    seen, groups = set(), []
    for start in sorted(neighbours):
        if start in seen:
            continue
        group, stack = [], [start]
        seen.add(start)
        while stack:
            province = stack.pop()
            group.append(province)
            for other in neighbours[province]:
                if other not in seen:
                    seen.add(other)
                    stack.append(other)
        groups.append(sorted(group))
    return sorted(groups, key=lambda g: (-len(g), g[0]))


def label_point(geometry):
    """A point well inside the province (its largest part), for labels and icons: the centroid, which looks
    centred, unless it lies outside or near an edge; then the point furthest from the edges."""
    part = max(geometry.geoms, key=lambda g: g.area) if isinstance(geometry, MultiPolygon) else geometry
    west, south, east, north = part.bounds
    inner = polylabel(part, tolerance=max(east - west, north - south) / 100)
    centroid = part.centroid
    edge = part.boundary
    if part.contains(centroid) and edge.distance(centroid) >= 0.6 * edge.distance(inner):
        return centroid
    return inner


def province_cities(gdf: gpd.GeoDataFrame, cities: gpd.GeoDataFrame, capital_ids: dict) -> dict:
    """Province ID -> its main city: in a capital province the owner's capital, elsewhere the largest city inside."""
    capital_of = {province: tag for tag, province in capital_ids.items()}
    joined = gpd.sjoin(cities.to_crs(gdf.crs), gdf[["id", "geometry"]], predicate="within")
    found = {}
    for province, inside in joined.groupby("id"):
        tag = capital_of.get(int(province))
        if tag:
            inside = inside[(inside["adm0cap"] == 1) & (inside["adm0_a3"] == tag)]
        if len(inside):
            best = inside.sort_values(["pop_max", "name"], ascending=[False, True]).iloc[0]
            found[int(province)] = {"name": best["name"], "point": best.geometry, "population": int(best["pop_max"]), "capital": bool(tag)}
    return found


def province_records(gdf: gpd.GeoDataFrame, neighbours: dict, extent: tuple, width: int, cities: dict | None = None,
                     economy: dict | None = None, terrain: dict | None = None, crossings: dict | None = None) -> list:
    """provinces.json entries, schema from PLAN §4."""
    cities = cities or {}
    economy = economy or {}
    crossings = crossings or {}
    to_pixel = ~raster_grid(extent, width)[0]
    records = []
    for row in gdf.sort_values("id").itertuples():
        point = label_point(row.geometry)
        col, line = to_pixel @ (point.x, point.y)
        records.append({
            "id": int(row.id),
            "adm1_code": row.adm1_code,
            "name": row.name,
            "country_1939": row.owner,
            "type": "land",
            "terrain": terrain[int(row.id)] if terrain else None,
            "city": _city_record(cities.get(int(row.id)), to_pixel),
            "centroid": [int(col), int(line)],
            "position_km": position_km(cities[int(row.id)]["point"] if int(row.id) in cities else point),
            "neighbours": neighbours[int(row.id)],
            "crossings": [
                {"to": other, "at": [int(v) for v in to_pixel @ (middle.x, middle.y)]}
                for other, middle in crossings.get(int(row.id), {}).items()
            ],
            "resources": economy.get(int(row.id), {}).get("resources", {}),
            "factory": economy.get(int(row.id), {}).get("factory", False),
            **({"port": True} if economy.get(int(row.id), {}).get("port") else {}),
        })
    return records


def owners_1939(gdf: gpd.GeoDataFrame, owners: dict):
    """The 1939 owner per province: today's country unless overrides.yaml maps its adm1_code or country to another.

    Split pieces (`<adm1_code>-<n>`) follow their original code."""
    known = set(gdf["adm0_a3"]) | {_base_code(code) for code in gdf["adm1_code"]}
    if unknown := set(owners) - known:
        raise ValueError(f"owners_1939 codes match no province or country: {sorted(unknown)}")
    return pd.Series(
        [owners.get(_base_code(code)) or owners.get(country, country) for code, country in zip(gdf["adm1_code"], gdf["adm0_a3"])],
        index=gdf.index,
    )


def add_borders(records: list, ids: np.ndarray) -> None:
    """Per neighbour, how far along the way there the border is (0 to 1): halfway between the last pixel of the one and
    the first of the other on the straight line, so halfway over water or a third province in between."""
    by_id = {record["id"]: record for record in records}
    for record in records:
        record["borders"] = [0.0] * len(record["neighbours"])
    for record in records:
        for i, other in enumerate(record["neighbours"]):
            if other < record["id"]:
                continue
            start, end = (np.array(r["city"]["position"] if r["city"] else r["centroid"]) for r in (record, by_id[other]))
            share = np.linspace(0, 1, 2 * int(np.hypot(*(end - start))) + 2)
            col, line = np.rint(start + (end - start) * share[:, None]).astype(int).T
            on_way = ids[line, col]
            here, there = share[on_way == record["id"]], share[on_way == other]
            at = ((here[-1] if here.size else 0.0) + (there[0] if there.size else 1.0)) / 2
            at = round(float(np.clip(at, *BORDER_RANGE)), 3)
            record["borders"][i] = at
            back = by_id[other]
            back["borders"][back["neighbours"].index(record["id"])] = round(1 - at, 3)


def _base_code(code: str) -> str:
    return "-".join(code.split("-")[:2])


# Even with a city on the border, armies stand clear of both cities.
BORDER_RANGE = (0.1, 0.9)


def capitals(gdf: gpd.GeoDataFrame, cities: gpd.GeoDataFrame) -> dict:
    """Owner tag -> ID of the province holding that country's capital city."""
    capital_cities = cities[cities["adm0cap"] == 1].to_crs(gdf.crs)
    found = {}
    for city in capital_cities.itertuples():
        hit = gdf[gdf.contains(city.geometry) & (gdf["owner"] == city.adm0_a3)]
        if len(hit):
            found[city.adm0_a3] = int(hit["id"].iloc[0])
    return found


def validate_owners(gdf: gpd.GeoDataFrame, countries: dict, capital_ids: dict) -> None:
    """Every land province has a known owner, and every country owns land and its own capital."""
    owners = set(gdf["owner"])
    if unknown := owners - set(countries):
        raise ValueError(f"owners missing from countries.yaml: {sorted(unknown)}")
    if empty := set(countries) - owners:
        raise ValueError(f"countries without provinces: {sorted(empty)}")
    owner_by_id = dict(zip(gdf["id"].astype(int), gdf["owner"]))
    for tag in countries:
        if tag not in capital_ids:
            raise ValueError(f"{tag} has no capital province")
        if owner_by_id[capital_ids[tag]] != tag:
            raise ValueError(f"capital of {tag} is not its own province")


def country_records(countries: dict, capital_ids: dict) -> list:
    """countries.json entries, in tag order."""
    return [
        {"tag": tag, "name": c["name"], "colour": c["colour"], "capital": capital_ids[tag]}
        for tag, c in sorted(countries.items())
    ]


_TO_KM = pyproj.Transformer.from_crs(MAP_CRS, KM_CRS, always_xy=True)


def position_km(point) -> list:
    """A MAP_CRS point as [x, y] km in KM_CRS, rounded to 0.1 km."""
    x, y = _TO_KM.transform(point.x, point.y)
    return [round(x / 1000, 1), round(y / 1000, 1)]


def _city_record(city: dict | None, to_pixel) -> dict | None:
    if city is None:
        return None
    col, line = to_pixel @ (city["point"].x, city["point"].y)
    return {"name": city["name"], "position": [int(col), int(line)], "population": city["population"], "capital": city["capital"]}


FACTORY_CITY_POPULATION = 400_000
STEEL_PER_DAY = 3


def _province_ids(gdf: gpd.GeoDataFrame, tag: str, names) -> dict:
    """Province names -> IDs among a country's own 1939 provinces; an unknown name fails."""
    own = dict(zip(gdf.loc[gdf["owner"] == tag, "name"], gdf.loc[gdf["owner"] == tag, "id"].astype(int)))
    for name in names:
        if name not in own:
            raise ValueError(f"{name} is not a {tag} province")
    return {name: own[name] for name in names}


def economy(gdf: gpd.GeoDataFrame, cities: dict, capital_ids: dict, rules: dict) -> dict:
    """Province ID -> daily resources and whether it has a factory (ADR-019). Manpower: 0.2 per province plus 1
    per million city people. Steel and oil: the hand-picked regions in rules. Factories: cities of at least
    FACTORY_CITY_POPULATION and every capital, with rules["factories"] adding and removing provinces.
    Ports: those in rules, where supplies come in (ADR-046)."""
    result = {}
    for row in gdf.itertuples():
        population = cities[int(row.id)]["population"] if int(row.id) in cities else 0
        result[int(row.id)] = {
            "resources": {"manpower": round(0.2 + population / 1e6, 2)},
            "factory": population >= FACTORY_CITY_POPULATION or int(row.id) in capital_ids.values(),
        }
    for tag, names in rules["steel"].items():
        for province in _province_ids(gdf, tag, names).values():
            result[province]["resources"]["steel"] = STEEL_PER_DAY
    for tag, amounts in rules["oil"].items():
        for name, province in _province_ids(gdf, tag, amounts).items():
            if amounts[name] <= 0:
                raise ValueError(f"oil in {name} must be positive")
            result[province]["resources"]["oil"] = amounts[name]
    factories = rules.get("factories") or {}
    for change, value in (("add", True), ("remove", False)):
        for tag, names in (factories.get(change) or {}).items():
            for province in _province_ids(gdf, tag, names).values():
                result[province]["factory"] = value
    for tag, names in (rules.get("ports") or {}).items():
        for province in _province_ids(gdf, tag, names).values():
            result[province]["port"] = True
    return result


TERRAIN_CITY_POPULATION = 1_000_000
TERRAIN_COLOURS = {  # and the terrains there are
    "plains": (196, 204, 140),
    "forest": (62, 110, 62),
    "hills": (176, 140, 92),
    "mountains": (120, 112, 112),
    "city": (190, 70, 60),
}


def terrain(gdf: gpd.GeoDataFrame, cities: dict, rules: dict) -> dict:
    """Province ID -> terrain (ADR-022): as listed in rules (owner tag -> terrain -> province names), else city
    from TERRAIN_CITY_POPULATION people, else plains."""
    listed = {}
    for tag, by_terrain in rules.items():
        for kind, names in by_terrain.items():
            if kind not in TERRAIN_COLOURS:
                raise ValueError(f"unknown terrain {kind} for {tag}")
            for name, province in _province_ids(gdf, tag, names).items():
                if province in listed:
                    raise ValueError(f"{name} has two terrains")
                listed[province] = kind
    big = {province for province, city in cities.items() if city["population"] >= TERRAIN_CITY_POPULATION}
    return {i: listed.get(i, "city" if i in big else "plains") for i in gdf["id"].astype(int)}


def unit_records(units: dict) -> dict:
    """units.json: unit types with speed, kind of target, attack against each kind, defence, cost and build time
    (ADR-018, ADR-019, ADR-032), terrain effects (ADR-022), and a name and use for the player, checked."""
    for name, unit in units.items():
        for key in ("speed_km_day", "target", "attack", "defence", "cost", "build_days"):
            if key not in unit:
                raise ValueError(f"unit type {name} has no {key}")
        for key in ("speed_km_day", "defence", "build_days"):
            if unit[key] <= 0:
                raise ValueError(f"unit type {name}: {key} must be positive")
        if unit["target"] not in TARGETS:
            raise ValueError(f"unit type {name}: unknown target {unit['target']}")
        for target in TARGETS:
            if unit["attack"].get(target, 0) <= 0:
                raise ValueError(f"unit type {name}: attack against {target} must be positive")
        for resource in unit["cost"]:
            if resource not in RESOURCES:
                raise ValueError(f"unit type {name} costs an unknown resource {resource}")
        for kind, effects in unit.get("terrain", {}).items():
            if kind not in TERRAIN_COLOURS:
                raise ValueError(f"unit type {name}: unknown terrain {kind}")
            for key in ("attack", "speed"):
                if not 0 < effects.get(key, 0) <= 1:
                    raise ValueError(f"unit type {name}: {kind} {key} must be above 0 and at most 1")
        for key in ("name", "use"):
            if not unit.get(key):
                raise ValueError(f"unit type {name} has no {key}")
    return units


def objective_record(goal: dict, places: dict, countries: dict) -> dict:
    """One objective of data/scenario_1939.yaml (ADR-049) with province IDs for names."""
    goal = dict(goal)
    day, called = goal.pop("date", None), goal.pop("called", None)
    if len(goal) != 1:
        raise ValueError(f"scenario: an objective has one kind, not {sorted(goal)}")
    (kind, value), = goal.items()
    if kind not in OBJECTIVES:
        raise ValueError(f"scenario: unknown kind of objective {kind}")
    if (day is not None) != OBJECTIVES[kind]["dated"]:
        raise ValueError(f"scenario: {kind} needs {'a' if OBJECTIVES[kind]['dated'] else 'no'} date")
    field = OBJECTIVES[kind]["field"]
    if field == "places":
        for name in value:
            if len(places.get(name, [])) != 1:
                raise ValueError(f"scenario: {name} in an objective is not one province")
        value = [places[name][0] for name in value]
    elif field == "country" and value not in countries:
        raise ValueError(f"scenario: unknown country {value}")
    record = {"kind": kind}
    if field:
        record[field] = value
    if day is not None:
        record["date"] = day.isoformat()
    if called:
        record["called"] = called
    return record


def scenario_records(scenario: dict, gdf: gpd.GeoDataFrame, countries: dict, unit_types=frozenset({"infantry"})) -> dict:
    """scenario_1939.json: wars as tag pairs, war aims and objectives per country, one entry per starting division with its province ID, daily
    imports per country (its own amounts over the defaults) and starting stockpiles (ADR-019).
    Divisions name their provinces, looked up among the country's own 1939 provinces; a count means
    infantry, a mapping gives counts per unit type."""
    def known(tag: str) -> str:
        if tag not in countries:
            raise ValueError(f"scenario: unknown country {tag}")
        return tag

    for a, b in scenario["wars"]:
        if known(a) == known(b):
            raise ValueError(f"scenario: {a} at war with itself")
    aims = scenario.get("aims", {})
    for tag, steps in aims.items():
        for step in steps:
            for target in step["against"]:
                if known(target) == known(tag):
                    raise ValueError(f"scenario: {tag} has itself as a war aim")
    divisions = []
    for tag, placed in scenario["divisions"].items():
        own = dict(zip(gdf.loc[gdf["owner"] == known(tag), "name"], gdf.loc[gdf["owner"] == tag, "id"].astype(int)))
        for name, counts in placed.items():
            if name not in own:
                raise ValueError(f"scenario: {name} is not a {tag} province")
            for unit_type, count in (counts.items() if isinstance(counts, dict) else [("infantry", counts)]):
                if unit_type not in unit_types:
                    raise ValueError(f"scenario: unknown unit type {unit_type}")
                divisions += [{"owner": tag, "province": own[name], "type": unit_type}] * count
    listed = dict(scenario.get("imports", {}))
    default = listed.pop("default", {})
    for tag in listed:
        known(tag)
    imports = {tag: {**default, **listed.get(tag, {})} for tag in countries}
    for tag, amounts in imports.items():
        for resource, amount in amounts.items():
            if resource not in RESOURCES:
                raise ValueError(f"scenario: unknown resource {resource} in {tag}'s imports")
            if amount < 0:
                raise ValueError(f"scenario: negative import of {resource} for {tag}")
    stockpiles = {known(tag): stock for tag, stock in scenario.get("stockpiles", {}).items()}
    for tag, stock in stockpiles.items():
        for resource, amount in stock.items():
            if resource not in RESOURCES:
                raise ValueError(f"scenario: unknown resource {resource} in {tag}'s stockpile")
            if amount < 0:
                raise ValueError(f"scenario: negative stockpile of {resource} for {tag}")
    places = gdf.groupby("name")["id"].apply(lambda ids: [int(i) for i in ids]).to_dict()
    objectives = {known(tag): [objective_record(goal, places, countries) for goal in goals] for tag, goals in scenario.get("objectives", {}).items()}
    return {"wars": [list(pair) for pair in scenario["wars"]], "aims": aims, "objectives": objectives, "divisions": divisions, "imports": imports, "stockpiles": stockpiles}


def write_json(records: list | dict, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(records, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def id_colour(province: int) -> tuple:
    """A stable, fairly light colour per ID: a hash, so it doesn't depend on which other IDs exist."""
    h = (province * 2654435761) & 0xFFFFFFFF
    return tuple(80 + ((h >> shift) & 0xFF) * 150 // 255 for shift in (0, 8, 16))


def render_preview(ids: np.ndarray, colours: dict | None = None) -> np.ndarray:
    """Province colours by ID hash, or from colours (ID -> RGB) when given."""
    colours = colours or {}
    palette = np.array(
        [SEA_COLOUR] + [colours.get(p) or id_colour(p) for p in range(1, int(ids.max()) + 1)], dtype=np.uint8
    )
    rgb = palette[ids]
    border = np.zeros(ids.shape, dtype=bool)
    border[:, :-1] |= ids[:, :-1] != ids[:, 1:]
    border[:-1, :] |= ids[:-1, :] != ids[1:, :]
    rgb[border] = 0
    return rgb


def write_png(rgb: np.ndarray, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgb, mode="RGB").save(path, optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--width", type=int, default=DEFAULT_WIDTH, help="raster width in pixels")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(message)s")

    regions = load_regions(REGIONS_FILE)
    overrides = yaml.safe_load(OVERRIDES_FILE.read_text())
    admin1 = english_names(gpd.read_file(f"zip://{ensure_admin1(RAW_DIR)}"), overrides.get("names") or {})
    selected = filter_provinces(admin1, regions["countries"], regions["bounds"]).to_crs(AREA_CRS)
    cities = prepare_cities(gpd.read_file(f"zip://{ensure_cities(RAW_DIR)}")).to_crs(AREA_CRS)
    aliases, pieces = {}, {}
    if regions["province_area_km2"]:
        target = regions["province_area_km2"] * 1e6
        selected, aliases = merge_small(selected, target)
        selected = name_after_big_cities(selected, cities, set(aliases.values()))
        selected, pieces = split_large(selected, cities, target, load_places(overrides["places"]).to_crs(AREA_CRS))
        selected, remerged = merge_small(selected, target)  # islands split off as tiny pieces
        aliases |= remerged
        log.info("balanced to ~%d km²: %d merged away, %d split", regions["province_area_km2"], len(aliases) - len(remerged), len(pieces))
    check_names(selected)
    provinces = assign_ids(project(selected))
    for country, count in count_by_country(provinces).items():
        log.info("%s %d", country, count)
    log.info("total %d", len(provinces))

    countries = yaml.safe_load(COUNTRIES_FILE.read_text())["countries"]
    provinces["owner"] = owners_1939(provinces, overrides.get("owners_1939") or {})
    capital_ids = capitals(provinces, cities)
    validate_owners(provinces, countries, capital_ids)
    neighbours = compute_neighbours(provinces, NEIGHBOUR_BUFFER_M)
    links = current_pairs(overrides["links"], provinces, aliases, pieces)
    crossings = sea_crossings(neighbours, provinces, links)
    add_links(neighbours, provinces, links)
    remove_links(neighbours, provinces, current_pairs(overrides["unlinks"], provinces, aliases, pieces))
    log.info("neighbour links %d", sum(map(len, neighbours.values())) // 2)
    name_by_id = dict(zip(provinces["id"].astype(int), provinces["name"]))
    groups = components(neighbours)
    log.info("connected groups %d, main group %d provinces", len(groups), len(groups[0]))
    for group in groups[1:]:
        log.info("  cut off: %s", ", ".join(name_by_id[p] for p in group[:3]) + (f" +{len(group) - 3}" if len(group) > 3 else ""))

    extent = raster_extent(provinces, regions["bounds"])
    ids = rasterise(provinces, extent, args.width)
    validate_raster(ids, provinces["id"].tolist(), MIN_PIXELS)
    write_png(encode_ids(ids), PROVINCES_PNG)
    log.info("wrote %s (%dx%d)", PROVINCES_PNG.relative_to(ROOT), ids.shape[1], ids.shape[0])
    main_cities = province_cities(provinces, cities, capital_ids)
    province_economy = economy(provinces, main_cities, capital_ids, overrides["resources"])
    province_terrain = terrain(provinces, main_cities, overrides["terrain"])
    records = province_records(provinces, neighbours, extent, args.width, main_cities, province_economy, province_terrain, crossings)
    add_borders(records, ids)
    country_list = country_records(countries, capital_ids)
    map_names.add_labels(records, country_list, ids)
    write_json(records, PROVINCES_JSON)
    log.info("wrote %s", PROVINCES_JSON.relative_to(ROOT))
    town_art.town().save(TOWN_PNG, optimize=True)
    Image.fromarray(ground.build(ids, records, extent, ensure_sheet(RAW_DIR))).save(GROUND_WEBP, quality=90, method=6)
    log.info("wrote %s", GROUND_WEBP.relative_to(ROOT))
    write_json(country_list, COUNTRIES_JSON)
    log.info("wrote %s", COUNTRIES_JSON.relative_to(ROOT))
    units = unit_records(yaml.safe_load(UNITS_FILE.read_text())["units"])
    write_json(units, UNITS_JSON)
    log.info("wrote %s", UNITS_JSON.relative_to(ROOT))
    write_json(scenario_records(yaml.safe_load(SCENARIO_FILE.read_text()), provinces, countries, set(units)), SCENARIO_JSON)
    log.info("wrote %s", SCENARIO_JSON.relative_to(ROOT))
    colour_by_tag = {tag: tuple(bytes.fromhex(c["colour"][1:])) for tag, c in countries.items()}
    write_png(render_preview(ids, {int(r.id): colour_by_tag[r.owner] for r in provinces.itertuples()}), PREVIEW_PNG)
    log.info("wrote %s", PREVIEW_PNG.relative_to(ROOT))
    write_png(render_preview(ids, {i: TERRAIN_COLOURS[kind] for i, kind in province_terrain.items()}), TERRAIN_PREVIEW_PNG)
    log.info("wrote %s", TERRAIN_PREVIEW_PNG.relative_to(ROOT))


if __name__ == "__main__":
    main()
