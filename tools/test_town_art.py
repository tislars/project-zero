import numpy as np

import town_art


def test_the_town_is_drawn_with_a_clear_edge():
    alpha = np.asarray(town_art.town())[..., 3]
    assert alpha.shape == (town_art.SIZE, town_art.SIZE)
    assert alpha.max() > 100
    inside = alpha[4:-4, 4:-4]
    assert int(alpha.astype(int).sum()) == int(inside.astype(int).sum())


def test_the_town_is_the_same_every_build():
    assert town_art.town().tobytes() == town_art.town().tobytes()
