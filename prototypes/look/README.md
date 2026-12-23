# Look options (prototype)

**Lars chose 2, the staff map, with historic 3D models** (painted miniatures, `art2.py`). The others were 1 iron, 3 blackout and 4 aerial;
their sprites came from an `art.py` that is only in the history of this folder. Nothing here is part of the game;
delete this folder once a look is built properly.

To make the screenshots again, with `WORK` an empty folder and `REPO` this repository:

1. Copy `game/` to `$WORK/g` and apply `game.patch` there. Copy `view_look.gd` to `view/look.gd`, `map_look.gdshader` to `view/`,
   `tools_look.gd` to `tools/look.gd` and `models.gd` to `tools/`.
2. Put BarlowCondensed-SemiBold, BarlowCondensed-Medium and CourierPrime-Bold (Google Fonts, OFL) in `fonts/`. The SemiBold needs the
   import settings of OldStandard-Bold (distance field).
3. `tiles.py $WORK/geo/t` downloads the heights. Put Natural Earth's 10m land, lakes, urban areas, rivers and Europe rivers as GeoJSON in
   `$WORK/geo/ne`. `layers.py` (needs scipy) then makes `relief.png` and `cover.png`.
4. Run `models.gd` with `$WORK/units` as its argument, then `art2.py`, for one sprite atlas per army.
5. `one.sh 2` writes four screenshots to `$WORK/out/2`.

Still to settle before one goes into the game:

- The heights are Terrain Tiles on AWS (several open sources, some want attribution). CLAUDE.md says to ship only Natural Earth, so this
  needs an ADR, or heights from a public domain source.
- The map shader takes about 130 samples per pixel for the soft borders, too many for a tablet. Bake the distance to the border into a
  small texture when a province changes hands.
- `relief.png` and `cover.png` are 20 MB as PNG.
- Woods follow the game's terrain per province, not real forests.
- Belgium, the Netherlands, Italy and the other smaller countries borrow the models of the big four (`Look.army_art`).
- The models hide province names under them, as the figures do today.
