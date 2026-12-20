import hashlib

import geopandas as gpd
import pytest
from shapely.geometry import box

import build_map

WGS84 = "EPSG:4326"


def provinces(*rows):
    return gpd.GeoDataFrame(
        {"name": [r[0] for r in rows], "iso_a2": [r[1] for r in rows]},
        geometry=[r[2] for r in rows],
        crs=WGS84,
    )


def test_filter_keeps_listed_countries_only():
    gdf = provinces(
        ("Utrecht", "NL", box(5, 52, 5.5, 52.3)),
        ("Lombardy", "IT", box(9, 45, 10, 46)),
    )
    kept = build_map.filter_provinces(gdf, countries=["NL"], bounds=(-11, 35, 20, 61))
    assert list(kept["name"]) == ["Utrecht"]


def test_filter_drops_provinces_outside_bounds():
    gdf = provinces(
        ("Brittany", "FR", box(-4, 47.5, -1, 48.8)),
        ("French Guiana", "FR", box(-54, 2, -51, 6)),
    )
    kept = build_map.filter_provinces(gdf, countries=["FR"], bounds=(-11, 35, 20, 61))
    assert list(kept["name"]) == ["Brittany"]


def test_project_uses_map_crs_and_keeps_orientation():
    gdf = provinces(
        ("West", "FR", box(-1, 45, 0, 46)),
        ("East", "DE", box(10, 50, 11, 51)),
    )
    projected = build_map.project(gdf)
    assert projected.crs == build_map.MAP_CRS
    west, east = projected.geometry.centroid
    assert west.x < 0 < east.x
    assert east.y > west.y > 0


def test_count_by_country():
    gdf = provinces(
        ("A", "NL", box(5, 52, 6, 53)),
        ("B", "NL", box(6, 52, 7, 53)),
        ("C", "BE", box(4, 50, 5, 51)),
    )
    assert build_map.count_by_country(gdf) == {"BE": 1, "NL": 2}


def test_load_regions(tmp_path):
    path = tmp_path / "regions.yaml"
    path.write_text("countries: [NL, BE]\nbounds: [-11, 35, 20, 61]\n")
    regions = build_map.load_regions(path)
    assert regions["countries"] == ["NL", "BE"]
    assert regions["bounds"] == (-11, 35, 20, 61)


def test_load_regions_rejects_bad_bounds(tmp_path):
    path = tmp_path / "regions.yaml"
    path.write_text("countries: [NL]\nbounds: [20, 35, -11, 61]\n")
    with pytest.raises(ValueError):
        build_map.load_regions(path)


def pin_checksum(monkeypatch, content):
    monkeypatch.setattr(build_map, "ADMIN1_SHA256", hashlib.sha256(content).hexdigest())


def test_ensure_admin1_skips_download_when_present(tmp_path, monkeypatch):
    existing = tmp_path / build_map.ADMIN1_FILE
    existing.write_bytes(b"zip")
    pin_checksum(monkeypatch, b"zip")
    monkeypatch.setattr(build_map, "download", lambda *args: pytest.fail("downloaded"))
    assert build_map.ensure_admin1(tmp_path) == existing


def test_ensure_admin1_rejects_changed_file(tmp_path, monkeypatch):
    (tmp_path / build_map.ADMIN1_FILE).write_bytes(b"other release")
    pin_checksum(monkeypatch, b"zip")
    with pytest.raises(ValueError, match="checksum"):
        build_map.ensure_admin1(tmp_path)


def test_ensure_admin1_rejects_and_removes_bad_download(tmp_path, monkeypatch):
    pin_checksum(monkeypatch, b"zip")
    monkeypatch.setattr(build_map, "download", lambda url, target: target.write_bytes(b"bad"))
    with pytest.raises(ValueError, match="checksum"):
        build_map.ensure_admin1(tmp_path)
    assert not (tmp_path / build_map.ADMIN1_FILE).exists()
