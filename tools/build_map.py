"""Build the province map data from Natural Earth admin-1."""

import argparse
import hashlib
import json
import logging
import urllib.request
from pathlib import Path

import geopandas as gpd
import numpy as np
import yaml
from PIL import Image
from rasterio import features, transform
from shapely.geometry import MultiPolygon, box
from shapely.ops import polylabel

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
REGIONS_FILE = ROOT / "data" / "regions.yaml"
OVERRIDES_FILE = ROOT / "data" / "overrides.yaml"
ADMIN1_FILE = "ne_10m_admin_1_states_provinces.zip"
ADMIN1_URL = f"https://naciscdn.org/naturalearth/10m/cultural/{ADMIN1_FILE}"
# Natural Earth 5.1.1. A new release can change provinces and their IDs, so bump this on purpose only.
ADMIN1_SHA256 = "efc59726337323058f9446210adc96673179cd344e053666ee3d28cb58ba2b05"
MAP_CRS = "ESRI:54003"  # Miller cylindrical, ADR-008
PROVINCES_PNG = ROOT / "game" / "data" / "provinces.png"
PROVINCES_JSON = ROOT / "game" / "data" / "provinces.json"
PREVIEW_PNG = ROOT / "out" / "preview.png"
SEA_COLOUR = (164, 196, 222)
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
    return {"countries": list(data["countries"]), "bounds": (west, south, east, north)}


def download(url: str, target: Path) -> None:
    partial = target.with_suffix(".part")
    urllib.request.urlretrieve(url, partial)
    partial.rename(target)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def ensure_admin1(raw_dir: Path) -> Path:
    target = Path(raw_dir) / ADMIN1_FILE
    if target.exists():
        if sha256(target) != ADMIN1_SHA256:
            raise ValueError(f"{target} does not match the pinned checksum; delete it to download again")
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    log.info("Downloading %s", ADMIN1_URL)
    download(ADMIN1_URL, target)
    if sha256(target) != ADMIN1_SHA256:
        target.unlink()
        raise ValueError(f"{ADMIN1_URL} does not match the pinned checksum; Natural Earth may have a new release")
    return target


def filter_provinces(gdf: gpd.GeoDataFrame, countries: list, bounds: tuple) -> gpd.GeoDataFrame:
    west, south, east, north = bounds
    points = gdf.geometry.representative_point()
    inside = points.x.between(west, east) & points.y.between(south, north)
    return gdf[gdf["iso_a2"].isin(countries) & inside].reset_index(drop=True)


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
    """A point well inside the province (its largest part), for labels and icons."""
    part = max(geometry.geoms, key=lambda g: g.area) if isinstance(geometry, MultiPolygon) else geometry
    west, south, east, north = part.bounds
    return polylabel(part, tolerance=max(east - west, north - south) / 100)


def province_records(gdf: gpd.GeoDataFrame, neighbours: dict, extent: tuple, width: int) -> list:
    """provinces.json entries, schema from PLAN §4. Terrain and cities come later."""
    to_pixel = ~raster_grid(extent, width)[0]
    records = []
    for row in gdf.sort_values("id").itertuples():
        point = label_point(row.geometry)
        col, line = to_pixel @ (point.x, point.y)
        records.append({
            "id": int(row.id),
            "adm1_code": row.adm1_code,
            "name": row.name,
            "country_1939": row.adm0_a3,  # modern owner until the 1939 overrides (M2-14)
            "type": "land",
            "terrain": None,
            "city": None,
            "centroid": [int(col), int(line)],
            "neighbours": neighbours[int(row.id)],
        })
    return records


def write_json(records: list, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(records, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def id_colour(province: int) -> tuple:
    """A stable, fairly light colour per ID: a hash, so it doesn't depend on which other IDs exist."""
    h = (province * 2654435761) & 0xFFFFFFFF
    return tuple(80 + ((h >> shift) & 0xFF) * 150 // 255 for shift in (0, 8, 16))


def render_preview(ids: np.ndarray) -> np.ndarray:
    palette = np.array([SEA_COLOUR] + [id_colour(p) for p in range(1, int(ids.max()) + 1)], dtype=np.uint8)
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
    admin1 = gpd.read_file(f"zip://{ensure_admin1(RAW_DIR)}")
    provinces = assign_ids(project(filter_provinces(admin1, regions["countries"], regions["bounds"])))
    for country, count in count_by_country(provinces).items():
        log.info("%s %d", country, count)
    log.info("total %d", len(provinces))

    overrides = yaml.safe_load(OVERRIDES_FILE.read_text())
    neighbours = compute_neighbours(provinces, NEIGHBOUR_BUFFER_M)
    add_links(neighbours, provinces, overrides["links"])
    remove_links(neighbours, provinces, overrides["unlinks"])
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
    write_json(province_records(provinces, neighbours, extent, args.width), PROVINCES_JSON)
    log.info("wrote %s", PROVINCES_JSON.relative_to(ROOT))
    write_png(render_preview(ids), PREVIEW_PNG)
    log.info("wrote %s", PREVIEW_PNG.relative_to(ROOT))


if __name__ == "__main__":
    main()
