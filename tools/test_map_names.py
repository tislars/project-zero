import json
import math

import numpy as np
import pytest

import build_map
import map_names


def corners(name: str, label: dict) -> np.ndarray:
    """The corners of the letters' box on the map."""
    left, top, right, bottom = np.array(map_names.ink_box(name)) * label["size"]
    angle = math.radians(label["angle"])
    turn = np.array([[math.cos(angle), -math.sin(angle)], [math.sin(angle), math.cos(angle)]])
    return np.array([[left, top], [right, top], [right, bottom], [left, bottom]]) @ turn.T + label["at"]


def share_inside(mask: np.ndarray, name: str, label: dict) -> float:
    a, b, _, d = corners(name, label)
    u, v = np.meshgrid(np.linspace(0, 1, 60), np.linspace(0, 1, 20))
    points = a + u[..., None] * (b - a) + v[..., None] * (d - a)
    x, y = np.floor(points).astype(int).reshape(-1, 2).T
    ok = (x >= 0) & (y >= 0) & (x < mask.shape[1]) & (y < mask.shape[0])
    return float((mask[y[ok], x[ok]]).sum() / len(x))


def bar(angle: float, length: float = 200, width: float = 36, side: int = 300) -> np.ndarray:
    """A mask of a bar through the middle at an angle, clockwise on the screen."""
    y, x = np.mgrid[:side, :side] - side / 2
    a = math.radians(angle)
    return (abs(x * math.cos(a) + y * math.sin(a)) < length / 2) & (abs(-x * math.sin(a) + y * math.cos(a)) < width / 2)


def test_a_name_in_a_wide_shape_is_level_and_centred():
    label = map_names.fit(bar(0), "Kielce", 10, 200)
    assert label["angle"] == 0
    assert np.allclose(corners("Kielce", label).mean(axis=0), [150, 150], atol=4)


@pytest.mark.parametrize("angle", [-50, 30, 80])
def test_a_name_follows_a_slanted_shape(angle):
    mask = bar(angle)
    label = map_names.fit(mask, "Kielce", 10, 200)
    assert abs(label["angle"] - angle) <= 10
    assert share_inside(mask, "Kielce", label) == 1


def test_a_name_is_never_upside_down():
    for angle in range(0, 180, 15):
        assert -90 < map_names.fit(bar(angle), "Kielce", 10, 200)["angle"] < 90


def test_sizes_stay_between_the_limits():
    assert map_names.fit(bar(0), "Kielce", 10, 20)["size"] == 20
    small = map_names.fit(bar(0, 30, 10), "Kielce", 10, 20)
    assert small["size"] == 10
    assert np.allclose(corners("Kielce", small).mean(axis=0), [150, 150], atol=4)


def test_a_name_too_large_for_its_shape_still_follows_it():
    label = map_names.fit(bar(45, 60, 14), "Kielce", 20, 30)
    assert label["size"] == 20 and abs(label["angle"] - 45) <= 10


def test_a_long_name_on_a_tiny_island_is_centred_on_it():
    label = map_names.fit(bar(0, 9, 9), "Alpes-de-Haute-Provence", 10, 30)
    assert np.allclose(corners("Alpes-de-Haute-Provence", label).mean(axis=0), [150, 150], atol=6)


def test_a_name_keeps_off_the_spot_where_units_stand_if_it_can():
    mask = bar(0, 200, 160)
    label = map_names.fit(mask, "Kielce", 10, 30, (150, 150))
    box = corners("Kielce", label)
    assert box[:, 1].max() <= 150 - map_names.UNIT_BOX[1] or box[:, 1].min() >= 150 + map_names.UNIT_BOX[3]
    # No room beside it: the name goes under the units rather than shrink away.
    assert map_names.fit(bar(0), "Kielce", 10, 30, (150, 150))["size"] == map_names.fit(bar(0), "Kielce", 10, 30)["size"]


@pytest.fixture(scope="module")
def built():
    ids = np.array(build_map.Image.open(build_map.PROVINCES_PNG)).astype(int)
    return ids[..., 0] + ids[..., 1] * 256, json.loads(build_map.PROVINCES_JSON.read_text()), json.loads(build_map.COUNTRIES_JSON.read_text())


def test_the_font_has_every_letter(built):
    _, provinces, countries = built
    assert map_names.missing_letters("Ж") == {"Ж"}
    assert map_names.missing_letters("".join(r["name"] + r["name"].upper() for r in provinces + countries)) == set()


def test_built_province_names_lie_inside_their_province(built):
    ids, provinces, _ = built
    for record in provinces:
        label = record["label"]
        assert map_names.PROVINCE_SIZES[0] <= label["size"] <= map_names.PROVINCE_SIZES[1]
        assert abs(label["angle"]) < 90
        inside = share_inside(ids == record["id"], record["name"], label)
        assert inside > 0.99 or (label["size"] == map_names.PROVINCE_SIZES[0] and inside > 0.6), (record["name"], inside)


def test_built_country_names_lie_inside_their_country(built):
    ids, provinces, countries = built
    for country in countries:
        own = np.isin(ids, [r["id"] for r in provinces if r["country_1939"] == country["tag"]])
        assert abs(country["label"]["angle"]) < 90
        assert share_inside(own, country["name"].upper(), country["label"]) > 0.95, country["name"]
