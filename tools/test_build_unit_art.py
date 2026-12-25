import json

import numpy as np
import pytest
from PIL import Image, ImageDraw

import build_unit_art as art

W, H = art.CELL[0] * art.SCALE, art.CELL[1] * art.SCALE


@pytest.fixture(scope="module")
def renders(tmp_path_factory):
    """Stand-ins for the rendered models: a hull with a gun to the right; in the battle pose the gun is longer."""
    folder = tmp_path_factory.mktemp("renders")
    muzzles = {}
    for army in art.ARMIES:
        for figure in art.FIGURES:
            image = Image.new("RGBA", (1024, 896))
            draw = ImageDraw.Draw(image)
            tip = 900 if figure.endswith("_fire") else 760
            draw.rectangle((200, 400, 600, 700), fill=(110, 112, 90, 255))
            draw.rectangle((600, 440, tip, 460), fill=(40, 40, 40, 255))
            image.save(folder / f"{army}_{figure}.png")
            if figure not in ("infantry", "motorised"):
                muzzles[f"{army}_{figure}"] = [tip, 450]
    (folder / "muzzles.json").write_text(json.dumps(muzzles))
    return folder


@pytest.fixture(scope="module")
def built(renders):
    return art.build(renders)


def cell(atlas, facts, name):
    column, row = facts["cells"][name]
    return np.asarray(atlas)[row * H : (row + 1) * H, column * W : (column + 1) * W]


def shipped():
    return Image.open(art.ATLAS_PNG).convert("RGBA"), json.loads(art.ATLAS_JSON.read_text())


@pytest.mark.parametrize("source", ["built", "shipped"])
def test_every_cell_is_drawn_and_keeps_clear_of_its_neighbours(source, built):
    atlas, facts = built if source == "built" else shipped()
    assert list(facts["cells"]) == list(art.CELLS)
    assert len({tuple(place) for place in facts["cells"].values()}) == len(art.CELLS)
    for name in art.CELLS:
        alpha = cell(atlas, facts, name)[..., 3]
        assert alpha.max() > 80, name
        pad = art.SCALE  # one screen pixel, so smaller mipmaps don't bleed
        assert not alpha[:pad].any() and not alpha[-pad:].any(), name
        assert not alpha[:, :pad].any() and not alpha[:, -pad:].any(), name


@pytest.mark.parametrize("source", ["built", "shipped"])
def test_figures_stand_on_the_same_ground(source, built):
    atlas, facts = built if source == "built" else shipped()
    for army in art.ARMIES:
        for figure in art.FIGURES:
            rows = np.flatnonzero(cell(atlas, facts, f"{army}_{figure}")[..., 3].max(axis=1) > 200)
            assert abs(rows[-1] / art.SCALE - art.GROUND) <= 2.5, (army, figure)


def test_a_figure_keeps_its_size_and_place_when_it_fires(built):
    calm, firing = (cell(*built, f"DEU_{figure}")[..., 3] > 200 for figure in ("infantry", "infantry_fire"))
    hull = slice(round(art.GROUND * art.SCALE) - 30, round(art.GROUND * art.SCALE) - 5)
    assert abs(np.flatnonzero(calm[hull].any(axis=0))[0] - np.flatnonzero(firing[hull].any(axis=0))[0]) <= 1
    assert abs(np.flatnonzero(calm.any(axis=1))[0] - np.flatnonzero(firing.any(axis=1))[0]) <= 1


@pytest.mark.parametrize("source", ["built", "shipped"])
def test_the_shot_leaves_the_end_of_the_gun(source, built):
    atlas, facts = built if source == "built" else shipped()
    firing = [figure for figure in art.FIGURES if figure not in ("infantry", "motorised")]
    assert set(facts["muzzles"]) == {f"{army}_{figure}" for army in art.ARMIES for figure in firing}
    for name, (x, y) in facts["muzzles"].items():
        alpha = cell(atlas, facts, name)[..., 3]
        column, row = round((x + art.CELL[0] / 2) * art.SCALE), round((y + art.GROUND) * art.SCALE)
        near = alpha[max(row - 12, 0) : row + 12, max(column - 12, 0) : column + 12]
        assert near.max() > 150, name


def test_the_armies_look_different():
    atlas, facts = shipped()
    for figure in ("infantry", "armour"):
        pictures = [cell(atlas, facts, f"{army}_{figure}").astype(int) for army in art.ARMIES]
        for i in range(len(pictures)):
            for j in range(i):
                both = (pictures[i][..., 3] > 200) & (pictures[j][..., 3] > 200)
                assert np.abs(pictures[i][both] - pictures[j][both]).mean() > 6, (figure, i, j)


def test_white_symbols_and_base_can_be_tinted(built):
    white = cell(*built, "white")
    assert (white[H // 2 - 30 : H // 2 + 30, W // 2 - 30 : W // 2 + 30] == 255).all()
    for name in [n for n in art.CELLS if n.endswith("_symbol")]:
        symbol = cell(*built, name)
        assert (symbol[symbol[..., 3] > 0][..., :3] == 255).all(), name
    base = cell(*built, "base")
    assert (base[..., 0] == base[..., 1]).all() and (base[..., 1] == base[..., 2]).all()


def test_the_same_models_give_the_same_atlas(renders, built):
    atlas, facts = art.build(renders)
    assert atlas.tobytes() == built[0].tobytes()
    assert facts == built[1]
