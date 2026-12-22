import numpy as np
from PIL import Image

import build_unit_art as art


FIGURES = ("infantry", "infantry_fire", "armour", "motorised", "motorised_fire", "anti_tank", "artillery", "armoured_car")


def cells():
    atlas = np.asarray(art.build())
    w, h = art.CELL[0] * art.SCALE, art.CELL[1] * art.SCALE
    for i, name in enumerate(art.CELLS):
        row, col = divmod(i, art.COLUMNS)
        yield name, atlas[row * h : (row + 1) * h, col * w : (col + 1) * w]


def test_every_cell_is_drawn_and_keeps_clear_of_its_neighbours():
    for name, cell in cells():
        alpha = cell[..., 3]
        assert alpha.max() > 200, name
        pad = art.SCALE  # one screen pixel, so smaller mipmaps don't bleed
        assert not alpha[:pad].any() and not alpha[-pad:].any(), name
        assert not alpha[:, :pad].any() and not alpha[:, -pad:].any(), name


def test_white_is_solid_in_the_middle_so_it_can_be_tinted():
    white = dict(cells())["white"]
    y, x = white.shape[0] // 2, white.shape[1] // 2
    assert (white[y - 30 : y + 30, x - 30 : x + 30] == 255).all()


def test_figures_stand_on_the_same_ground():
    found = dict(cells())
    for name in FIGURES:
        rows = np.flatnonzero(found[name][..., 3].max(axis=1) > 200)
        assert abs(rows[-1] / art.SCALE - art.GROUND) <= 2, name


def test_the_shipped_atlas_is_what_the_script_draws():
    with Image.open(art.ATLAS_PNG) as shipped:
        assert np.array_equal(np.asarray(shipped), np.asarray(art.build()))


def test_paint_is_grey_and_stays_inside_its_figure():
    found = dict(cells())
    for name in FIGURES:
        paint = found[name + "_paint"]
        assert (paint[..., 0] == paint[..., 1]).all() and (paint[..., 1] == paint[..., 2]).all(), name
        assert (found[name][..., 3][paint[..., 3] > 0] > 200).all(), name
        assert (paint[..., 3] > 200).sum() > 0.2 * (found[name][..., 3] > 200).sum(), name
