import numpy as np

import terrain_art

KINDS = list(terrain_art.SYMBOLS)


def small_map():
    """Five provinces of 200x200 side by side, one per terrain, in a sea."""
    ids = np.zeros((240, 1040), dtype=np.uint16)
    for i in range(len(KINDS)):
        ids[20:220, 20 + i * 200:220 + i * 200] = i + 1
    records = [{"id": i + 1, "terrain": kind, "city": None} for i, kind in enumerate(KINDS)]
    return ids, records


def test_every_terrain_gets_its_own_symbols_clear_of_the_borders():
    ids, records = small_map()
    sheet = np.asarray(terrain_art.atlas())[..., 3]
    n = terrain_art.CELL
    drawn = {kind: 0 for kind in KINDS}
    for cell, x, y, size in terrain_art.place(ids, records):
        kind = KINDS[cell // terrain_art.VARIANTS]
        drawn[kind] += 1
        row, column = divmod(cell, terrain_art.VARIANTS)
        lines, columns = np.nonzero(sheet[row * n:row * n + n, column * n:column * n + n])
        on_map = ids[(y - size + lines * size / n).astype(int), (x - size / 2 + columns * size / n).astype(int)]
        assert (on_map == KINDS.index(kind) + 1).all()
    assert all(count > 0 for count in drawn.values()), drawn


def test_symbols_are_placed_from_north_to_south_so_the_nearer_one_overlaps():
    rows = [y for _, _, y, _ in terrain_art.place(*small_map())]
    assert rows == sorted(rows)


def test_a_province_too_small_for_a_symbol_stays_empty():
    ids = np.zeros((60, 60), dtype=np.uint16)
    ids[20:30, 20:30] = 1
    assert terrain_art.place(ids, [{"id": 1, "terrain": "mountains", "city": None}]) == []


def test_houses_crowd_around_the_city():
    ids = np.ones((400, 400), dtype=np.uint16)
    placed = terrain_art.place(ids, [{"id": 1, "terrain": "city", "city": {"position": [100, 100]}}])
    near = sum(x < 200 and y < 200 for _, x, y, _ in placed)
    assert near > len(placed) / 2


def test_a_city_on_the_edge_of_its_province_gets_as_many_houses():
    ids = np.ones((400, 400), dtype=np.uint16)
    for position in ([200, 200], [399, 200]):
        placed = terrain_art.place(ids, [{"id": 1, "terrain": "city", "city": {"position": position}}])
        assert len(placed) == terrain_art.HOUSES


def test_atlas_cells_are_drawn_with_a_clear_edge():
    atlas = np.asarray(terrain_art.atlas())
    n = terrain_art.CELL
    assert atlas.shape == (n * len(KINDS), n * terrain_art.VARIANTS, 4)
    for top in range(0, atlas.shape[0], n):
        for left in range(0, atlas.shape[1], n):
            alpha = atlas[top:top + n, left:left + n, 3]
            assert alpha.max() > 100
            edge = 4
            assert not alpha[:edge].any() and not alpha[-edge:].any() and not alpha[:, :edge].any() and not alpha[:, -edge:].any()


def test_the_art_is_the_same_every_build():
    ids, records = small_map()
    assert terrain_art.place(ids, records) == terrain_art.place(ids, records)
    assert terrain_art.atlas().tobytes() == terrain_art.atlas().tobytes()
