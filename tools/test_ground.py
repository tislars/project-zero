import numpy as np
import pytest
import rasterio
from rasterio.transform import from_origin
from shapely.geometry import LineString, box

import ground

N = 160


def flat(value=100.0):
    return np.full((N, N), value, dtype=np.float32)


def layers(**changes):
    """A plain of 100 metres on the left, a sea of 50 metres deep on the right."""
    ids = np.zeros((N, N), dtype=np.uint16)
    ids[:, :100] = 1
    height = np.where(ids > 0, 100.0, -50.0).astype(np.float32)
    empty = np.zeros((N, N), dtype=np.float32)
    return {"ids": ids, "land": ids > 0, "height": height, "water": empty, "towns": empty, "woods": empty} | changes


def luminance(rgb):
    return rgb.astype(float).mean(axis=2)


def test_slopes_facing_the_north_west_are_lit_and_the_others_dark():
    x = np.arange(N, dtype=np.float32)
    ridge = np.broadcast_to(1000 - np.abs(x - 80) * 12, (N, N)).astype(np.float32)
    shade = ground.hill_shade(ridge)
    assert shade[80, 40] > 1.02 > 0.98 > shade[80, 120]
    assert ground.hill_shade(flat())[80, 80] == pytest.approx(1.0)


def test_height_lines_follow_the_steps_and_skip_flat_land():
    slope = np.broadcast_to(np.linspace(300, 900, N), (N, N)).astype(np.float32)
    lines = ground.height_lines(slope)[80]
    peaks = np.flatnonzero((lines[1:-1] > lines[:-2]) & (lines[1:-1] >= lines[2:]) & (lines[1:-1] > 0.5)) + 1
    assert len(peaks) == 2  # 500 and 750 metres
    assert np.allclose(slope[80][peaks], [500, 750], atol=4)
    assert ground.height_lines(flat(500.0)).max() == 0


def test_woods_grow_where_the_province_is_forest():
    ids = np.ones((N, N), dtype=np.uint16)
    ids[:, 80:] = 2
    woods = ground.woods(ids, [{"id": 1, "terrain": "forest"}, {"id": 2, "terrain": "plains"}])
    assert woods[:, :60].mean() > 3 * woods[:, 100:].mean()
    assert 0 <= woods.min() and woods.max() <= 1


def test_the_sheet_shows_water_towns_and_land_outside_the_game():
    plain = luminance(ground.paint(**layers()))
    here = np.zeros((N, N), dtype=np.float32)
    here[70:90, 40:60] = 1
    assert luminance(ground.paint(**layers(water=here)))[80, 50] < plain[80, 50] - 20
    assert luminance(ground.paint(**layers(towns=here)))[80, 50] < plain[80, 50] - 20
    outside = layers()
    outside["ids"] = np.where(np.arange(N) < 50, 0, outside["ids"]).astype(np.uint16)
    assert luminance(ground.paint(**outside))[80, 20] < plain[80, 20] - 20, "darker, but still land"


def test_the_sheet_is_padded_so_the_gpu_can_compress_it():
    cut = {name: layer[:N - 3] for name, layer in layers().items()}
    sheet = ground.paint(**cut)
    assert sheet.shape == (N, N, 3)
    assert (sheet[-1] == sheet[N - 4]).all()


def test_the_same_map_gives_the_same_sheet():
    assert (ground.paint(**layers()) == ground.paint(**layers())).all()


def test_heights_come_onto_the_map_grid(tmp_path):
    # One degree of land rising to the east, in 0.01 degree steps, in two files side by side.
    for i, west in enumerate((0.0, 0.5)):
        data = np.broadcast_to(np.linspace(west * 1000, west * 1000 + 490, 50), (100, 50)).astype(np.float32)
        with rasterio.open(tmp_path / f"{i}.tif", "w", driver="GTiff", width=50, height=100, count=1, dtype="float32",
                           crs="EPSG:4326", transform=from_origin(west, 51, 0.01, 0.01)) as out:
            out.write(data, 1)
    extent = tuple(v * 111319.49 for v in (0.2, 0, 0.8, 0))
    south, north = ground.to_map_y(50.2), ground.to_map_y(50.8)
    height = ground.heights(sorted(tmp_path.glob("*.tif")), (extent[0], south, extent[2], north), (60, 60))
    assert height.shape == (60, 60)
    assert np.allclose(height[30], np.linspace(200, 790, 60), atol=15)


def test_heights_missing_from_the_files_stop_the_build(tmp_path):
    with rasterio.open(tmp_path / "a.tif", "w", driver="GTiff", width=10, height=10, count=1, dtype="float32",
                       crs="EPSG:4326", transform=from_origin(0, 51, 0.01, 0.01)) as out:
        out.write(np.ones((10, 10), dtype=np.float32), 1)
    with pytest.raises(ValueError, match="height"):
        ground.heights([tmp_path / "a.tif"], (0, ground.to_map_y(50), 111319, ground.to_map_y(51)), (20, 20))


def test_shapes_are_drawn_with_soft_edges():
    drawn = ground.draw([(box(2.5, 0, 6, 10), 1.0)], (0, 0, 10, 10), (10, 10))
    assert drawn[5].tolist() == [0, 0, 0.5, 1, 1, 1, 0, 0, 0, 0]
    river = ground.draw([(LineString([(0, 5), (10, 5)]).buffer(0.6), 0.5)], (0, 0, 10, 10), (10, 10))
    assert 0 < river.max() <= 0.5
