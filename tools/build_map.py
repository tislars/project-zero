"""Build the province map data from Natural Earth admin-1."""

import hashlib
import logging
import urllib.request
from pathlib import Path

import geopandas as gpd
import yaml

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
REGIONS_FILE = ROOT / "data" / "regions.yaml"
ADMIN1_FILE = "ne_10m_admin_1_states_provinces.zip"
ADMIN1_URL = f"https://naciscdn.org/naturalearth/10m/cultural/{ADMIN1_FILE}"
# Natural Earth 5.1.1. A new release can change provinces and their IDs, so bump this on purpose only.
ADMIN1_SHA256 = "efc59726337323058f9446210adc96673179cd344e053666ee3d28cb58ba2b05"
MAP_CRS = "ESRI:54003"  # Miller cylindrical, ADR-008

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


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    regions = load_regions(REGIONS_FILE)
    admin1 = gpd.read_file(f"zip://{ensure_admin1(RAW_DIR)}")
    provinces = project(filter_provinces(admin1, regions["countries"], regions["bounds"]))
    for country, count in count_by_country(provinces).items():
        log.info("%s %d", country, count)
    log.info("total %d", len(provinces))


if __name__ == "__main__":
    main()
