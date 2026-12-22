import numpy as np
import pytest
from PIL import Image

import build_icon


@pytest.mark.parametrize("design", build_icon.DESIGNS)
def test_layers_fill_their_size_and_keep_the_drawing_in_the_safe_zone(design):
    foreground, background = build_icon.DESIGNS[design]()
    assert foreground.size == background.size == (432, 432)
    assert np.asarray(background)[..., 3].min() == 255
    alpha = np.asarray(foreground)[..., 3]
    y, x = np.mgrid[:432, :432] - 215.5
    outside = (np.hypot(x, y) > build_icon.SAFE / 2) & (alpha > 0)
    if design == "A":
        outside &= y < 20  # the soldier's shoulders run off the icon
    assert not outside.any()


def test_the_shipped_icon_is_what_the_script_draws():
    for name, image in build_icon.build().items():
        with Image.open(build_icon.ICON_DIR / name) as shipped:
            assert np.array_equal(np.asarray(shipped), np.asarray(image)), name
