import datetime
import hashlib
import json

import geopandas as gpd
import numpy as np
import pytest
import shapely
import shapely.affinity
from PIL import Image
from shapely.geometry import Polygon, box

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


def squares():
    gdf = gpd.GeoDataFrame(
        {"adm1_code": ["C-3", "A-1", "B-2"], "iso_a2": ["NL", "NL", "BE"]},
        geometry=[box(20, 0, 30, 10), box(0, 0, 10, 10), box(10, 0, 20, 10)],
        crs=build_map.MAP_CRS,
    )
    return build_map.assign_ids(gdf)


def test_assign_ids_is_stable_and_starts_at_one():
    gdf = squares()
    assert dict(zip(gdf["adm1_code"], gdf["id"])) == {"A-1": 1, "B-2": 2, "C-3": 3}


def test_encode_id_in_red_and_green():
    ids = np.array([[0, 1, 300]], dtype=np.uint16)
    rgb = build_map.encode_ids(ids)
    assert rgb.tolist() == [[[0, 0, 0], [1, 0, 0], [44, 1, 0]]]


def test_rasterise_three_squares_without_antialiasing():
    gdf = squares()
    ids = build_map.rasterise(gdf, extent=(0, -5, 30, 15), width=30)
    assert ids.shape == (20, 30)
    assert set(np.unique(ids)) == {0, 1, 2, 3}
    assert ids[0, 0] == 0  # above the squares: sea
    assert ids[10, 5] == 1 and ids[10, 15] == 2 and ids[10, 25] == 3


def test_raster_extent_is_clipped_to_bounds():
    gdf = gpd.GeoDataFrame(geometry=[box(-14, 42, 17, 61)], crs=WGS84)
    west, _, east, _ = build_map.raster_extent(build_map.project(gdf), bounds=(-11, 35, 20, 61))
    clipped_west, _, clipped_east, _ = build_map.project(
        gpd.GeoDataFrame(geometry=[box(-11, 42, 17, 61)], crs=WGS84)
    ).total_bounds
    margin = build_map.EXTENT_MARGIN * (clipped_east - clipped_west) * 1.5
    assert west == pytest.approx(clipped_west, abs=margin)
    assert east == pytest.approx(clipped_east, abs=margin)


def test_validate_fails_on_missing_province():
    ids = np.array([[0, 1, 1]], dtype=np.uint16)
    with pytest.raises(ValueError, match="missing"):
        build_map.validate_raster(ids, expected=[1, 2], min_pixels=1)


def test_validate_fails_on_unknown_id():
    ids = np.array([[0, 1, 7]], dtype=np.uint16)
    with pytest.raises(ValueError, match="unknown"):
        build_map.validate_raster(ids, expected=[1], min_pixels=1)


def test_validate_warns_on_small_province(caplog):
    ids = np.array([[1, 1, 1, 2]], dtype=np.uint16)
    build_map.validate_raster(ids, expected=[1, 2], min_pixels=2)
    assert "2 has 1 pixels" in caplog.text


def test_write_png_is_lossless_rgb(tmp_path):
    ids = np.array([[0, 1], [300, 65535]], dtype=np.uint16)
    path = tmp_path / "provinces.png"
    build_map.write_png(build_map.encode_ids(ids), path)
    with Image.open(path) as image:
        assert image.mode == "RGB"
        decoded = np.asarray(image).astype(np.uint32)
    assert (decoded[..., 0] + decoded[..., 1] * 256).tolist() == ids.tolist()


def test_assign_ids_rejects_duplicate_codes():
    gdf = gpd.GeoDataFrame({"adm1_code": ["X-1", "X-1"]}, geometry=[box(0, 0, 1, 1), box(1, 0, 2, 1)])
    with pytest.raises(ValueError, match="adm1_code"):
        build_map.assign_ids(gdf)


def neighbour_squares():
    # A and B share an edge; C is 0.5 m from B (a sliver); D is far away.
    gdf = gpd.GeoDataFrame(
        {"adm1_code": ["A", "B", "C", "D"]},
        geometry=[box(0, 0, 10, 10), box(10, 0, 20, 10), box(20.5, 0, 30, 10), box(100, 0, 110, 10)],
        crs=build_map.MAP_CRS,
    )
    return build_map.assign_ids(gdf)


def test_neighbours_touch_and_bridge_slivers():
    neighbours = build_map.compute_neighbours(neighbour_squares(), buffer=1)
    assert neighbours == {1: [2], 2: [1, 3], 3: [2], 4: []}


def test_neighbours_are_symmetric_without_self():
    neighbours = build_map.compute_neighbours(neighbour_squares(), buffer=1)
    for province, others in neighbours.items():
        assert province not in others
        for other in others:
            assert province in neighbours[other]


def test_add_links_connects_both_ways():
    gdf = neighbour_squares()
    neighbours = build_map.compute_neighbours(gdf, buffer=1)
    build_map.add_links(neighbours, gdf, [["A", "D"]])
    assert neighbours[1] == [2, 4]
    assert neighbours[4] == [1]


def test_sea_crossings_lie_halfway_between_links_that_do_not_touch():
    gdf = neighbour_squares()
    neighbours = build_map.compute_neighbours(gdf, buffer=1)
    crossings = build_map.sea_crossings(neighbours, gdf, [["A", "D"], ["A", "B"]])
    assert crossings.keys() == {1, 4}, "A and B touch"
    assert crossings[1].keys() == {4}
    assert crossings[1][4] == crossings[4][1]
    assert crossings[1][4].x == 55


def test_add_links_rejects_unknown_code():
    gdf = neighbour_squares()
    with pytest.raises(ValueError, match="NOPE"):
        build_map.add_links(build_map.compute_neighbours(gdf, buffer=1), gdf, [["A", "NOPE"]])


def test_remove_links_disconnects_both_ways():
    gdf = neighbour_squares()
    neighbours = build_map.compute_neighbours(gdf, buffer=1)
    build_map.remove_links(neighbours, gdf, [["B", "C"]])
    assert neighbours[2] == [1]
    assert neighbours[3] == []


def test_remove_links_rejects_pair_that_is_not_linked():
    gdf = neighbour_squares()
    with pytest.raises(ValueError, match="not neighbours"):
        build_map.remove_links(build_map.compute_neighbours(gdf, buffer=1), gdf, [["A", "D"]])


def test_components_sorted_largest_first():
    assert build_map.components({1: [2], 2: [1, 3], 3: [2], 4: [], 5: [6], 6: [5]}) == [[1, 2, 3], [5, 6], [4]]


def named_squares():
    gdf = squares().assign(name=["A", "B", "C"], adm0_a3=["NLD", "BEL", "NLD"], owner=["NLD", "BEL", "NLD"])
    return gdf


def test_province_records_follow_schema():
    gdf = named_squares()
    records = build_map.province_records(gdf, {1: [2], 2: [1, 3], 3: [2]}, extent=(0, -5, 30, 15), width=30)
    assert [r["id"] for r in records] == [1, 2, 3]
    assert records[0] == {
        "id": 1,
        "adm1_code": "A-1",
        "name": "A",
        "country_1939": "NLD",
        "type": "land",
        "terrain": None,
        "city": None,
        "centroid": [5, 10],
        "position_km": build_map.position_km(build_map.label_point(gdf.geometry.iloc[0])),
        "neighbours": [2],
        "crossings": [],
        "resources": {},
        "factory": False,
    }


def test_label_point_lies_inside_concave_province():
    u_shape = Polygon([(0, 0), (30, 0), (30, 30), (20, 30), (20, 10), (10, 10), (10, 30), (0, 30)])
    gdf = build_map.assign_ids(
        gpd.GeoDataFrame({"adm1_code": ["U"], "name": ["U"], "adm0_a3": ["NLD"], "owner": ["NLD"]}, geometry=[u_shape], crs=build_map.MAP_CRS)
    )
    extent = (0, 0, 30, 30)
    ids = build_map.rasterise(gdf, extent, width=30)
    x, y = build_map.province_records(gdf, {1: []}, extent, width=30)[0]["centroid"]
    assert ids[y, x] == 1


def test_province_records_hold_the_crossings_in_pixels():
    middle = shapely.Point(15, 5)
    records = build_map.province_records(named_squares(), {1: [3], 2: [], 3: [1]}, (0, -5, 30, 15), 30, crossings={1: {3: middle}, 3: {1: middle}})
    assert [r["crossings"] for r in records] == [[{"to": 3, "at": [15, 10]}], [], [{"to": 1, "at": [15, 10]}]]


def test_write_json_is_deterministic(tmp_path):
    records = build_map.province_records(named_squares(), {1: [2], 2: [1, 3], 3: [2]}, (0, -5, 30, 15), 30)
    first, second = tmp_path / "a.json", tmp_path / "b.json"
    build_map.write_json(records, first)
    build_map.write_json(records, second)
    assert first.read_bytes() == second.read_bytes()
    assert json.loads(first.read_text())[2]["name"] == "C"


def test_preview_colour_depends_only_on_id():
    a = build_map.render_preview(np.array([[1, 1, 1], [1, 1, 1], [1, 1, 1]], dtype=np.uint16))
    b = build_map.render_preview(np.array([[5, 5, 5], [5, 1, 1], [5, 1, 1]], dtype=np.uint16))
    assert a[0, 0].tolist() == b[2, 2].tolist()


def test_preview_draws_black_borders_between_provinces_and_coast():
    ids = np.array([[1, 1, 2, 2], [1, 1, 2, 2], [0, 0, 0, 0], [0, 0, 0, 0]], dtype=np.uint16)
    preview = build_map.render_preview(ids)
    assert preview[0, 1].tolist() == [0, 0, 0]  # 1 | 2
    assert preview[1, 0].tolist() == [0, 0, 0]  # 1 above sea
    assert preview[0, 0].tolist() != [0, 0, 0]
    assert preview[3, 3].tolist() == list(build_map.SEA_COLOUR)


EQUAL_AREA = build_map.AREA_CRS
KM = 1000


def regions_km(*rows):
    """Provinces as (code, name, iso_a2, box in km) in the equal-area CRS."""
    return gpd.GeoDataFrame(
        {"adm1_code": [r[0] for r in rows], "name": [r[1] for r in rows], "iso_a2": [r[2] for r in rows]},
        geometry=[box(*(v * KM for v in r[3])) for r in rows],
        crs=EQUAL_AREA,
    )


def cities_km(*rows):
    return gpd.GeoDataFrame(
        {"name": [r[0] for r in rows], "pop_max": [r[1] for r in rows]},
        geometry=gpd.points_from_xy([r[2] * KM for r in rows], [r[3] * KM for r in rows]),
        crs=EQUAL_AREA,
    )


def test_load_regions_reads_province_area(tmp_path):
    path = tmp_path / "regions.yaml"
    path.write_text("countries: [NL]\nbounds: [-11, 35, 20, 61]\nprovince_area_km2: 7000\n")
    assert build_map.load_regions(path)["province_area_km2"] == 7000


def test_small_province_merges_into_smallest_neighbour_of_its_own_country():
    gdf = regions_km(
        ("NL-1", "Tiny", "NL", (0, 0, 1, 1)),
        ("NL-2", "Middle", "NL", (1, 0, 4, 1)),
        ("NL-3", "Big", "NL", (0, 1, 4, 3)),
        ("BE-1", "Belgian", "BE", (-1, 0, 0, 1)),
    )
    merged, aliases = build_map.merge_small(gdf, target_m2=4 * KM * KM)
    assert sorted(merged["adm1_code"]) == ["BE-1", "NL-2", "NL-3"]
    middle = merged.set_index("adm1_code").loc["NL-2"]
    assert middle["name"] == "Middle"
    assert middle.geometry.area == pytest.approx(4 * KM * KM)
    assert aliases == {"NL-1": "NL-2"}


def test_merge_never_crosses_a_country_border_and_leaves_lone_provinces():
    gdf = regions_km(
        ("LU-1", "Lux", "LU", (0, 0, 1, 1)),
        ("BE-1", "Belgian", "BE", (1, 0, 2, 1)),
    )
    merged, aliases = build_map.merge_small(gdf, target_m2=4 * KM * KM)
    assert sorted(merged["adm1_code"]) == ["BE-1", "LU-1"]
    assert aliases == {}


def test_small_island_merges_into_nearest_province_of_its_country():
    gdf = regions_km(
        ("GB-1", "Island", "GB", (0, 10, 1, 11)),
        ("GB-2", "Near", "GB", (0, 0, 3, 3)),
        ("GB-3", "Far", "GB", (20, 0, 23, 3)),
    )
    merged, aliases = build_map.merge_small(gdf, target_m2=12 * KM * KM)
    assert aliases["GB-1"] == "GB-2"


def test_large_province_splits_into_equal_pieces_named_after_cities():
    gdf = regions_km(("DE-1", "Long", "DE", (0, 0, 8, 2)))
    cities = cities_km(("West", 500, 1, 1), ("East", 900, 7, 1), ("Village", 10, 6.5, 1.2), ("Outside", 10**6, 50, 50))
    split, pieces = build_map.split_large(gdf, cities, target_m2=8 * KM * KM)
    assert len(split) == 2
    assert split.geometry.union_all().area == pytest.approx(16 * KM * KM)
    assert split.geometry.area.min() > 0.8 * 8 * KM * KM
    assert sorted(split["name"]) == ["East", "West"]
    assert list(split["iso_a2"]) == ["DE", "DE"]
    assert pieces == {"DE-1": sorted(split["adm1_code"])}
    assert all(code.startswith("DE-1-") for code in split["adm1_code"])


def test_split_without_cities_numbers_the_pieces():
    gdf = regions_km(("AT-1", "Tyrol", "AT", (0, 0, 9, 3)))
    split, _ = build_map.split_large(gdf, cities_km(), target_m2=9 * KM * KM)
    assert sorted(split["name"]) == ["Tyrol 1", "Tyrol 2", "Tyrol 3"]


def test_a_piece_without_a_city_takes_the_first_place_listed_inside_it():
    gdf = regions_km(("AT-1", "Tyrol", "AT", (0, 0, 9, 3)))
    places = cities_km(("Town", 0, 8, 1), ("Hamlet", 0, 8.2, 1), ("Suburb", 0, 1.2, 1)).drop(columns="pop_max")
    split, _ = build_map.split_large(gdf, cities_km(("City", 500, 1, 1)), target_m2=9 * KM * KM, places=places)
    assert sorted(split["name"]) == ["City", "Town", "Tyrol 2"]


def test_check_names_lists_placeholders_and_duplicates():
    build_map.check_names(regions_km(("A-1", "Graz", "AT", (0, 0, 1, 1)), ("A-2", "Linz", "AT", (1, 0, 2, 1))))
    with pytest.raises(ValueError, match=r"Styria 1 \(A-1-1\) near \[0\.0\d*, 0\.0\d*\]"):
        build_map.check_names(regions_km(("A-1-1", "Styria 1", "AT", (0, 0, 1, 1))))
    with pytest.raises(ValueError, match="Graz"):
        build_map.check_names(regions_km(("A-1", "Graz", "AT", (0, 0, 1, 1)), ("A-2", "Graz", "AT", (1, 0, 2, 1))))


def test_the_shipped_map_has_unique_names_without_split_numbers():
    names = [p["name"] for p in json.loads(build_map.PROVINCES_JSON.read_text())]
    assert [n for n in names if n[-1].isdigit()] == []
    assert len(set(names)) == len(names)


def test_split_is_deterministic_and_leaves_normal_provinces_alone():
    gdf = regions_km(("DE-1", "Long", "DE", (0, 0, 8, 2)), ("DE-2", "Normal", "DE", (0, 2, 3, 5)))
    cities = cities_km(("West", 500, 1, 1), ("East", 900, 7, 1))
    first, _ = build_map.split_large(gdf, cities, target_m2=8 * KM * KM)
    second, _ = build_map.split_large(gdf, cities, target_m2=8 * KM * KM)
    assert first.geometry.geom_equals(second.geometry).all()
    assert "DE-2" in set(first["adm1_code"])


def test_resolve_override_code_follows_merges_and_picks_nearest_piece():
    gdf = regions_km(("DE-1-1", "West", "DE", (0, 0, 4, 2)), ("DE-1-2", "East", "DE", (4, 0, 8, 2)), ("NL-2", "Mid", "NL", (9, 0, 10, 2)))
    aliases, pieces = {"NL-1": "NL-2"}, {"DE-1": ["DE-1-1", "DE-1-2"]}
    assert build_map.resolve_code("NL-1", "DE-1", gdf, aliases, pieces) == "NL-2"
    assert build_map.resolve_code("DE-1", "NL-1", gdf, aliases, pieces) == "DE-1-2"
    assert build_map.resolve_code("NL-2", "DE-1", gdf, aliases, pieces) == "NL-2"


def test_merged_province_with_a_big_city_is_named_after_it():
    gdf = regions_km(("GB-1", "Lewisham", "GB", (0, 0, 2, 2)), ("GB-2", "Kent", "GB", (2, 0, 4, 2)), ("GB-3", "Devon", "GB", (4, 0, 6, 2)))
    cities = cities_km(("London", 8_000_000, 1, 1), ("Canterbury", 50_000, 3, 1), ("Exeter", 2_000_000, 5, 1))
    named = build_map.name_after_big_cities(gdf, cities, survivors={"GB-1", "GB-2"})
    assert list(named["name"]) == ["London", "Kent", "Devon"]


def test_pockets_go_to_the_piece_they_border_and_islands_stay():
    west = shapely.union_all([box(0, 0, 2, 2), box(5, 0, 6, 1), box(0, 5, 1, 6)])
    east = box(2, 0, 5, 2)
    fixed = build_map.remove_pockets([west, east])
    assert fixed[0].equals(shapely.union_all([box(0, 0, 2, 2), box(0, 5, 1, 6)]))
    assert fixed[1].equals(shapely.union_all([box(2, 0, 5, 2), box(5, 0, 6, 1)]))


def test_merge_alias_chain_points_to_final_survivor():
    gdf = regions_km(
        ("NL-1", "A", "NL", (0, 0, 1, 1)),
        ("NL-2", "B", "NL", (1, 0, 2.5, 1)),
        ("NL-3", "C", "NL", (2.5, 0, 6.5, 1)),
    )
    merged, aliases = build_map.merge_small(gdf, target_m2=6 * KM * KM)
    assert list(merged["adm1_code"]) == ["NL-3"]
    assert aliases == {"NL-1": "NL-3", "NL-2": "NL-3"}


def test_small_split_piece_merges_and_overrides_follow_both_steps():
    aliases = {"GB-9": "GB-1", "GB-1-2": "GB-1-1"}
    pieces = {"GB-1": ["GB-1-1", "GB-1-2"]}
    gdf = regions_km(("GB-1-1", "Inverness", "GB", (0, 0, 4, 4)), ("FR-1", "Calais", "FR", (5, 0, 6, 1)))
    assert build_map.resolve_code("GB-9", "FR-1", gdf, aliases, pieces) == "GB-1-1"
    assert build_map.resolve_code("GB-1-2", "FR-1", gdf, aliases, pieces) == "GB-1-1"


def test_split_cuts_the_mainland_and_islands_join_the_nearest_piece():
    land = shapely.union_all([box(0, 0, 8, 2), box(8.5, 0, 9.5, 1), box(-3, 0, -2, 1)])
    gdf = gpd.GeoDataFrame(
        {"adm1_code": ["DK-1"], "name": ["Islands"], "iso_a2": ["DK"]},
        geometry=[shapely.affinity.scale(land, KM, KM, origin=(0, 0))],
        crs=EQUAL_AREA,
    )
    split, _ = build_map.split_large(gdf, cities_km(), target_m2=9 * KM * KM)
    assert len(split) == 2
    west, east = sorted(split.geometry, key=lambda g: g.bounds[0])
    assert west.bounds[0] == pytest.approx(-3 * KM) and west.bounds[2] == pytest.approx(4 * KM, abs=0.5 * KM)
    assert east.bounds[0] == pytest.approx(4 * KM, abs=0.5 * KM) and east.bounds[2] == pytest.approx(9.5 * KM)


def test_split_borders_are_wavy_not_straight():
    gdf = regions_km(("DE-1", "Long", "DE", (0, 0, 160, 40)))
    split, _ = build_map.split_large(gdf, cities_km(), target_m2=3200 * KM * KM)
    west, east = sorted(split.geometry, key=lambda g: g.centroid.x)
    border = west.boundary.intersection(east.boundary)
    assert border.length > 1.15 * 40 * KM
    assert min(west.area, east.area) > 0.8 * 3200 * KM * KM


def test_owners_1939_follow_overrides_and_default_to_today():
    gdf = named_squares().assign(adm0_a3=["DEU", "AUT", "NLD"])
    assert build_map.owners_1939(gdf, {"AUT": "DEU"}).tolist() == ["DEU", "DEU", "NLD"]


def test_capital_is_the_province_holding_the_capital_city():
    gdf = named_squares().assign(owner=["NLD", "BEL", "NLD"])
    cities = gpd.GeoDataFrame(
        {"adm0cap": [1, 1, 0, 1], "adm0_a3": ["NLD", "BEL", "NLD", "AUT"]},
        geometry=gpd.points_from_xy([25, 15, 5, 5], [5, 5, 5, 5]),
        crs=gdf.crs,
    )
    assert build_map.capitals(gdf, cities) == {"NLD": 3, "BEL": 2}


def test_validate_owners_accepts_known_countries_with_their_capital():
    gdf = named_squares().assign(owner=["NLD", "BEL", "NLD"])
    build_map.validate_owners(gdf, {"NLD": {}, "BEL": {}}, {"NLD": 1, "BEL": 2})


@pytest.mark.parametrize("countries, capitals, message", [
    ({"NLD": {}}, {"NLD": 1}, "BEL"),  # owner missing from countries
    ({"NLD": {}, "BEL": {}}, {"NLD": 1}, "no capital"),
    ({"NLD": {}, "BEL": {}}, {"NLD": 1, "BEL": 1}, "not its own"),
    ({"NLD": {}, "BEL": {}, "LUX": {}}, {"NLD": 1, "BEL": 2}, "LUX"),  # country without provinces
])
def test_validate_owners_rejects(countries, capitals, message):
    gdf = named_squares().assign(owner=["NLD", "BEL", "NLD"])
    with pytest.raises(ValueError, match=message):
        build_map.validate_owners(gdf, countries, capitals)


def test_country_records_hold_tag_name_colour_and_capital():
    countries = {"NLD": {"name": "Netherlands", "colour": "#e08a3c"}}
    assert build_map.country_records(countries, {"NLD": 3}) == [
        {"tag": "NLD", "name": "Netherlands", "colour": "#e08a3c", "capital": 3},
    ]


def test_preview_can_colour_by_country():
    ids = np.array([[1, 1, 2, 2]], dtype=np.uint16)
    preview = build_map.render_preview(ids, {1: (10, 20, 30), 2: (10, 20, 30)})
    assert preview[0, 0].tolist() == [10, 20, 30]


def test_owners_1939_by_province_code_win_and_follow_split_pieces():
    gdf = named_squares().assign(adm0_a3=["POL", "POL", "RUS"], adm1_code=["POL-1-2", "POL-2", "RUS-9"])
    owners = {"POL-1": "DEU", "RUS-9": "DEU", "RUS": "SOV"}
    assert build_map.owners_1939(gdf, owners).tolist() == ["DEU", "POL", "DEU"]


def test_owners_1939_rejects_codes_that_match_nothing():
    gdf = named_squares().assign(adm0_a3=["POL", "POL", "RUS"], adm1_code=["POL-1-2", "POL-2", "RUS-9"])
    with pytest.raises(ValueError, match="POL-7"):
        build_map.owners_1939(gdf, {"POL-7": "DEU"})


def city_points(rows, crs):
    return gpd.GeoDataFrame(
        {"name": [r[0] for r in rows], "pop_max": [r[1] for r in rows], "adm0cap": [r[2] for r in rows], "adm0_a3": [r[3] for r in rows]},
        geometry=gpd.points_from_xy([r[4] for r in rows], [r[5] for r in rows]),
        crs=crs,
    )


def test_province_city_is_the_largest_inside_or_the_capital():
    gdf = named_squares()
    cities = city_points([
        ("Small", 1_000, 0, "NLD", 2, 5),
        ("Big", 90_000, 0, "NLD", 8, 5),
        ("Port", 500_000, 0, "BEL", 12, 5),
        ("Seat", 200_000, 1, "BEL", 18, 5),
    ], gdf.crs)
    found = build_map.province_cities(gdf, cities, {"BEL": 2})
    assert found[1]["name"] == "Big" and not found[1]["capital"]
    assert found[2]["name"] == "Seat" and found[2]["capital"]
    assert 3 not in found


def test_province_records_hold_the_city_in_pixels():
    gdf = named_squares()
    cities = build_map.province_cities(gdf, city_points([("Big", 90_000, 0, "NLD", 8, 5)], gdf.crs), {})
    records = build_map.province_records(gdf, {1: [], 2: [], 3: []}, (0, -5, 30, 15), 30, cities)
    assert records[0]["city"] == {"name": "Big", "position": [8, 10], "population": 90_000, "capital": False}
    assert records[1]["city"] is None


def test_english_names_drop_voivodeship_and_take_overrides():
    gdf = gpd.GeoDataFrame(
        {"adm1_code": ["POL-1", "ITA-2", "DEU-3"], "name": ["Opole", "Bozen", "Bayern"],
         "name_en": ["Opole Voivodeship", "Trentino-South Tyrol", "Bavaria"]},
        geometry=[box(0, 0, 1, 1)] * 3, crs=WGS84,
    )
    named = build_map.english_names(gdf, {"ITA-2": "South Tyrol"})
    assert named["name"].tolist() == ["Opole", "South Tyrol", "Bavaria"]


def test_cities_use_lower_case_columns_and_english_names():
    raw = gpd.GeoDataFrame(
        {"NAME": ["København"], "NAME_EN": ["Copenhagen"], "POP_MAX": [1], "ADM0CAP": [1], "ADM0_A3": ["DNK"]},
        geometry=gpd.points_from_xy([12.5], [55.7]), crs=WGS84,
    )
    cities = build_map.prepare_cities(raw)
    assert cities["name"].tolist() == ["Copenhagen"]
    assert cities["adm0cap"].tolist() == [1]


def test_label_point_is_the_centroid_when_it_sits_well_inside():
    long_box = box(0, 0, 40, 10)
    point = build_map.label_point(long_box)
    assert (round(point.x), round(point.y)) == (20, 5)


def test_label_point_keeps_clear_of_an_enclave_hole():
    ring = box(0, 0, 40, 40).difference(box(21, 17, 27, 23))  # centroid sits just beside the hole
    point = build_map.label_point(ring)
    assert ring.boundary.distance(point) > 5


def test_position_km_gives_true_distances_in_europe():
    lonlat = gpd.GeoSeries(gpd.points_from_xy([4.90, 2.35], [52.37, 48.86]), crs=WGS84).to_crs(build_map.MAP_CRS)
    amsterdam, paris = (build_map.position_km(p) for p in lonlat)
    assert np.hypot(amsterdam[0] - paris[0], amsterdam[1] - paris[1]) == pytest.approx(430, abs=5)
    assert amsterdam == [round(v, 1) for v in amsterdam]


def test_province_records_place_position_at_the_city_else_the_label_point():
    gdf = named_squares()
    cities = build_map.province_cities(gdf, city_points([("Big", 90_000, 0, "NLD", 8, 5)], gdf.crs), {})
    records = build_map.province_records(gdf, {1: [], 2: [], 3: []}, (0, -5, 30, 15), 30, cities)
    assert records[0]["position_km"] == build_map.position_km(cities[1]["point"])
    assert records[1]["position_km"] == build_map.position_km(build_map.label_point(gdf.geometry.iloc[1]))


def scenario_provinces():
    return gpd.GeoDataFrame(
        {"id": [1, 2, 3, 4], "name": ["Berlin", "Warsaw", "Luxembourg", "Luxembourg"], "owner": ["DEU", "POL", "BEL", "LUX"]},
        geometry=[box(i, 0, i + 1, 1) for i in range(4)],
    )


def test_scenario_records_turn_names_into_ids():
    scenario = {
        "wars": [["DEU", "POL"]],
        "aims": {"DEU": [{"against": ["POL"]}, {"against": ["BEL", "LUX"]}]},
        "divisions": {"DEU": {"Berlin": 2}, "LUX": {"Luxembourg": 1}},
    }
    countries = {"DEU": {}, "POL": {}, "BEL": {}, "LUX": {}}
    assert build_map.scenario_records(scenario, scenario_provinces(), countries) == {
        "wars": [["DEU", "POL"]],
        "aims": {"DEU": [{"against": ["POL"]}, {"against": ["BEL", "LUX"]}]},
        "divisions": [
            {"owner": "DEU", "province": 1, "type": "infantry"},
            {"owner": "DEU", "province": 1, "type": "infantry"},
            {"owner": "LUX", "province": 4, "type": "infantry"},
        ],
        "objectives": {},
        "imports": {tag: {} for tag in countries},
        "stockpiles": {},
    }


def test_scenario_records_turn_objectives_into_records():
    day = datetime.date(1940, 9, 1)
    goals = [{"take": ["Warsaw", "Berlin"]}, {"hold": ["Berlin"], "date": day, "called": "the capital"}, {"own": 10, "date": day}, {"lose": 0, "date": day},
             {"stands": "POL", "date": day}, {"take_from_attacker": True}]
    records = build_map.scenario_records({"wars": [], "divisions": {}, "objectives": {"DEU": goals}}, scenario_provinces(), {"DEU": {}, "POL": {}})
    assert records["objectives"] == {"DEU": [
        {"kind": "take", "places": [2, 1]},
        {"kind": "hold", "places": [1], "date": "1940-09-01", "called": "the capital"},
        {"kind": "own", "count": 10, "date": "1940-09-01"},
        {"kind": "lose", "count": 0, "date": "1940-09-01"},
        {"kind": "stands", "country": "POL", "date": "1940-09-01"},
        {"kind": "take_from_attacker"},
    ]}


@pytest.mark.parametrize("goal, error", [
    ({"take": ["Atlantis"]}, "not one province"),
    ({"take": ["Luxembourg"]}, "not one province"),
    ({"take": ["Berlin"], "date": datetime.date(1940, 9, 1)}, "no date"),
    ({"hold": ["Berlin"]}, "a date"),
    ({"stands": "XXX", "date": datetime.date(1940, 9, 1)}, "unknown country"),
    ({"dance": 1}, "unknown kind"),
    ({"own": 1, "lose": 1}, "one kind"),
])
def test_scenario_records_reject_bad_objectives(goal, error):
    with pytest.raises(ValueError, match=error):
        build_map.scenario_records({"wars": [], "divisions": {}, "objectives": {"DEU": [goal]}}, scenario_provinces(), {"DEU": {}})


def test_scenario_records_fill_in_imports_and_keep_stockpiles():
    scenario = {
        "wars": [], "divisions": {},
        "imports": {"default": {"manpower": 3, "steel": 2, "oil": 1}, "DEU": {"oil": 5}},
        "stockpiles": {"DEU": {"manpower": 200, "steel": 60, "oil": 40}},
    }
    records = build_map.scenario_records(scenario, scenario_provinces(), {"DEU": {}, "POL": {}})
    assert records["imports"] == {
        "DEU": {"manpower": 3, "steel": 2, "oil": 5},
        "POL": {"manpower": 3, "steel": 2, "oil": 1},
    }
    assert records["stockpiles"] == {"DEU": {"manpower": 200, "steel": 60, "oil": 40}}


@pytest.mark.parametrize("scenario, error", [
    ({"wars": [["DEU", "XXX"]], "divisions": {}}, "unknown country"),
    ({"wars": [["DEU", "DEU"]], "divisions": {}}, "with itself"),
    ({"wars": [], "divisions": {}, "aims": {"DEU": [{"against": ["XXX"]}]}}, "unknown country"),
    ({"wars": [], "divisions": {}, "aims": {"DEU": [{"against": ["DEU"]}]}}, "itself"),
    ({"wars": [], "divisions": {"XXX": {"Berlin": 1}}}, "unknown country"),
    ({"wars": [], "divisions": {"DEU": {"Warsaw": 1}}}, "not a DEU province"),
    ({"wars": [], "divisions": {"DEU": {"Atlantis": 1}}}, "not a DEU province"),
    ({"wars": [], "divisions": {}, "imports": {"XXX": {"oil": 1}}}, "unknown country"),
    ({"wars": [], "divisions": {}, "imports": {"DEU": {"oil": -1}}}, "negative import of oil"),
    ({"wars": [], "divisions": {}, "imports": {"default": {"gold": 1}}}, "gold"),
    ({"wars": [], "divisions": {}, "stockpiles": {"XXX": {"oil": 1}}}, "unknown country"),
    ({"wars": [], "divisions": {}, "stockpiles": {"DEU": {"gold": 1}}}, "gold"),
    ({"wars": [], "divisions": {}, "stockpiles": {"DEU": {"oil": -1}}}, "stockpile"),
])
def test_scenario_records_reject_bad_entries(scenario, error):
    countries = {"DEU": {}, "POL": {}, "BEL": {}, "LUX": {}}
    with pytest.raises(ValueError, match=error):
        build_map.scenario_records(scenario, scenario_provinces(), countries)


def test_unit_records_keep_every_type_with_its_stats():
    units = {"infantry": {"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {"manpower": 10, "steel": 5}, "build_days": 3, "name": "Infantry", "use": "Holds ground"}}
    assert build_map.unit_records(units) == {"infantry": {"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {"manpower": 10, "steel": 5}, "build_days": 3, "name": "Infantry", "use": "Holds ground"}}


@pytest.mark.parametrize("unit, error", [
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}}, "build_days"),
    ({"speed_km_day": 0, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3}, "speed_km_day"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 0, "cost": {}, "build_days": 3}, "defence"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {"gold": 1}, "build_days": 3}, "gold"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3, "terrain": {"swamp": {"attack": 0.5, "speed": 0.5}}}, "unknown terrain swamp"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3, "terrain": {"forest": {"attack": 0.5}}}, "speed"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3, "terrain": {"forest": {"attack": 1.5, "speed": 0.5}}}, "forest attack"),
    ({"speed_km_day": 40, "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3}, "no target"),
    ({"speed_km_day": 40, "target": "naval", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3}, "unknown target naval"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4}, "defence": 4, "cost": {}, "build_days": 3}, "attack against armoured"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 0}, "defence": 4, "cost": {}, "build_days": 3}, "attack against armoured"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3, "use": "Holds ground"}, "no name"),
    ({"speed_km_day": 40, "target": "soft", "attack": {"soft": 4, "armoured": 3}, "defence": 4, "cost": {}, "build_days": 3, "name": "Infantry"}, "no use"),
])
def test_unit_records_reject_bad_types(unit, error):
    with pytest.raises(ValueError, match=error):
        build_map.unit_records({"infantry": unit})


def test_scenario_records_keep_a_division_type():
    scenario = {"wars": [], "divisions": {"DEU": {"Berlin": {"armour": 1}}}}
    records = build_map.scenario_records(scenario, scenario_provinces(), {"DEU": {}}, {"infantry", "armour"})
    assert records["divisions"] == [{"owner": "DEU", "province": 1, "type": "armour"}]


def test_scenario_records_reject_an_unknown_type():
    scenario = {"wars": [], "divisions": {"DEU": {"Berlin": {"cavalry": 1}}}}
    with pytest.raises(ValueError, match="unknown unit type cavalry"):
        build_map.scenario_records(scenario, scenario_provinces(), {"DEU": {}}, {"infantry"})


def economy_provinces():
    return gpd.GeoDataFrame(
        {"id": [1, 2, 3], "name": ["Essen", "Drenthe", "Paris"], "owner": ["DEU", "NLD", "FRA"]},
        geometry=[box(i, 0, i + 1, 1) for i in range(3)],
    )


def city(population):
    return {"name": "x", "point": shapely.Point(0, 0), "population": population, "capital": False}


def test_economy_gives_manpower_steel_oil_and_factories():
    cities = {1: city(1_742_135), 3: city(10_000)}
    rules = {"steel": {"DEU": ["Essen"]}, "oil": {"NLD": {"Drenthe": 2}}}
    assert build_map.economy(economy_provinces(), cities, {"FRA": 3}, rules) == {
        1: {"resources": {"manpower": 1.94, "steel": 3}, "factory": True},  # 0.2 + 1.74 M people; big city
        2: {"resources": {"manpower": 0.2, "oil": 2}, "factory": False},
        3: {"resources": {"manpower": 0.21}, "factory": True},  # the capital
    }


def test_economy_factory_overrides():
    rules = {"steel": {}, "oil": {}, "factories": {"add": {"NLD": ["Drenthe"]}, "remove": {"FRA": ["Paris"]}}}
    economy = build_map.economy(economy_provinces(), {}, {"FRA": 3}, rules)
    assert economy[2]["factory"] and not economy[3]["factory"]


@pytest.mark.parametrize("rules, error", [
    ({"steel": {"DEU": ["Atlantis"]}, "oil": {}}, "Atlantis is not a DEU province"),
    ({"steel": {"NLD": ["Essen"]}, "oil": {}}, "Essen is not a NLD province"),
    ({"steel": {}, "oil": {"DEU": {"Essen": 0}}}, "oil"),
])
def test_economy_rejects_bad_rules(rules, error):
    with pytest.raises(ValueError, match=error):
        build_map.economy(economy_provinces(), {}, {}, rules)


def test_province_records_carry_the_economy():
    gdf = named_squares().assign(adm1_code=["A-1", "A-2", "A-3"], owner=["NLD", "NLD", "NLD"])
    economy = {1: {"resources": {"manpower": 0.2, "steel": 3}, "factory": True}}
    records = build_map.province_records(gdf, {1: [2], 2: [1, 3], 3: [2]}, (0, -5, 30, 15), 30, economy=economy)
    assert records[0]["resources"] == {"manpower": 0.2, "steel": 3}
    assert records[0]["factory"] is True
    assert records[1]["resources"] == {} and records[1]["factory"] is False


def test_ports_of_loose_parts():
    rules = {"steel": {}, "oil": {}, "ports": {"NLD": ["Drenthe"]}}
    assert [record.get("port", False) for record in build_map.economy(economy_provinces(), {}, {}, rules).values()] == [False, True, False]
    records = build_map.province_records(named_squares().assign(adm1_code=["A-1", "A-2", "A-3"], owner=["NLD"] * 3), {1: [2], 2: [1, 3], 3: [2]}, (0, -5, 30, 15), 30, economy={2: {"port": True}})
    assert [record.get("port", False) for record in records] == [False, True, False]


def test_terrain_is_plains_unless_listed_or_a_big_city():
    rules = {"NLD": {"forest": ["Drenthe"]}}
    cities = {1: city(1_000_000), 3: city(999_999)}
    assert build_map.terrain(economy_provinces(), cities, rules) == {1: "city", 2: "forest", 3: "plains"}


def test_a_listed_terrain_wins_over_a_big_city():
    assert build_map.terrain(economy_provinces(), {1: city(2_000_000)}, {"DEU": {"hills": ["Essen"]}})[1] == "hills"


@pytest.mark.parametrize("rules, error", [
    ({"DEU": {"swamp": ["Essen"]}}, "unknown terrain swamp"),
    ({"DEU": {"forest": ["Drenthe"]}}, "Drenthe is not a DEU province"),
    ({"DEU": {"forest": ["Essen"], "hills": ["Essen"]}}, "Essen has two terrains"),
])
def test_terrain_rejects_bad_rules(rules, error):
    with pytest.raises(ValueError, match=error):
        build_map.terrain(economy_provinces(), {}, rules)


def test_province_records_carry_the_terrain_and_fail_without_one():
    gdf = named_squares().assign(adm1_code=["A-1", "A-2", "A-3"], owner=["NLD", "NLD", "NLD"])
    neighbours = {1: [2], 2: [1, 3], 3: [2]}
    records = build_map.province_records(gdf, neighbours, (0, -5, 30, 15), 30, terrain={1: "forest", 2: "plains", 3: "city"})
    assert [r["terrain"] for r in records] == ["forest", "plains", "city"]
    with pytest.raises(KeyError):
        build_map.province_records(gdf, neighbours, (0, -5, 30, 15), 30, terrain={1: "forest", 2: "plains"})


def test_the_shipped_map_has_the_expected_terrain():
    provinces = json.loads(build_map.PROVINCES_JSON.read_text())
    terrain = {(p["country_1939"], p["name"]): p["terrain"] for p in provinces}
    assert set(terrain.values()) == set(build_map.TERRAIN_COLOURS)
    assert terrain["FRA", "Ardennes"] == terrain["BEL", "Belgian Luxembourg"] == "forest"
    assert "mountains" in [t for (tag, _), t in terrain.items() if tag == "CHE"]
    assert terrain["FRA", "Paris"] == "city"
    assert terrain["BEL", "Antwerp"] == "plains"
    dutch = [t for (tag, _), t in terrain.items() if tag == "NLD"]
    assert dutch.count("plains") > len(dutch) / 2


def border_records(*points):
    return [
        {"id": i, "city": None, "centroid": list(point), "neighbours": [n for n in range(1, len(points) + 1) if n != i]}
        for i, point in enumerate(points, 1)
    ]


def test_borders_lie_where_the_line_between_the_cities_changes_province():
    ids = np.ones((5, 101), dtype=np.uint16)
    ids[:, 70:] = 2
    records = border_records((0, 2), (100, 2))
    build_map.add_borders(records, ids)
    assert records[0]["borders"] == [pytest.approx(0.7, abs=0.01)]
    assert records[1]["borders"] == [pytest.approx(0.3, abs=0.01)]


def test_the_border_between_provinces_that_do_not_touch_is_halfway_between_them():
    ids = np.zeros((5, 101), dtype=np.uint16)
    ids[:, :20] = 1
    ids[:, 60:] = 2
    records = border_records((0, 2), (100, 2))
    build_map.add_borders(records, ids)
    assert records[0]["borders"] == [pytest.approx(0.4, abs=0.01)]


def test_a_city_at_the_border_still_leaves_room_to_stand_clear_of_it():
    ids = np.full((5, 101), 2, dtype=np.uint16)
    ids[:, 0] = 1
    records = border_records((0, 2), (100, 2))
    build_map.add_borders(records, ids)
    assert records[0]["borders"] == [0.1]
    assert records[1]["borders"] == [0.9]


def test_borders_start_from_the_city_and_follow_the_order_of_the_neighbours():
    ids = np.ones((101, 101), dtype=np.uint16)
    ids[:, 60:] = 2
    ids[80:, :60] = 3
    records = border_records((50, 50), (100, 0), (0, 100))
    records[0]["city"] = {"position": [0, 0]}
    build_map.add_borders(records, ids)
    assert records[0]["borders"] == [pytest.approx(0.6, abs=0.01), pytest.approx(0.8, abs=0.01)]
