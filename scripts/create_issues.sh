#!/usr/bin/env bash
# Creates the milestones, labels and issues for M0–M2 of Project Zero.
# Usage: run from the repo root, after `gh auth login` and `gh repo create`.
#   ./scripts/create_issues.sh
# Safe to re-run: existing milestones, labels and issues (same title) are skipped.
set -euo pipefail

command -v gh >/dev/null || { echo "gh CLI not found"; exit 1; }
REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
echo "Repo: $REPO"

# --- Milestones -------------------------------------------------------------
ensure_milestone() {
  local title="$1" desc="$2"
  if gh api "repos/$REPO/milestones?state=all&per_page=100" --jq '.[].title' | grep -Fxq "$title"; then
    echo "  milestone exists: $title"
  else
    gh api "repos/$REPO/milestones" -f title="$title" -f description="$desc" >/dev/null
    echo "  milestone created: $title"
  fi
}

echo "Milestones..."
ensure_milestone "M0 Foundation"              "Gate: an empty app runs on the tablet"
ensure_milestone "M1 Tappable map"            "Gate: Lars thinks it looks like Call of War"
ensure_milestone "M2 Countries and ownership" "Gate: a province visibly changes owner"

# --- Labels -----------------------------------------------------------------
echo "Labels..."
gh label create setup --color 6E7781 --description "Repo, tooling, builds" --force >/dev/null
gh label create tools --color 1F6FEB --description "Python map pipeline" --force >/dev/null
gh label create view  --color 8250DF --description "Godot view, shader, camera" --force >/dev/null
gh label create sim   --color 1A7F37 --description "Simulation and game rules" --force >/dev/null
gh label create data  --color BF8700 --description "Map and country data" --force >/dev/null
gh label create style --color CF222E --description "Visual style" --force >/dev/null

# --- Issues -----------------------------------------------------------------
EXISTING="$(gh issue list --state all --limit 500 --json title --jq '.[].title')"

issue() {
  local title="$1" milestone="$2" labels="$3" body="$4"
  if grep -Fxq "$title" <<<"$EXISTING"; then
    echo "  exists: $title"
    return
  fi
  gh issue create --title "$title" --milestone "$milestone" --label "$labels" --body "$body" >/dev/null
  echo "  created: $title"
}

echo "Issues..."

issue "[M0-1] Set up repo and Godot project" "M0 Foundation" "setup" "$(cat <<'EOF'
**Goal:** an empty Godot 4 project with the folder structure from `docs/PLAN.md` §5–6.

**Acceptance criteria**
- [ ] `game/` with `project.godot` (Compatibility renderer, landscape, display name *Project Zero*)
- [ ] Folders `game/sim`, `game/view`, `game/ui`, `game/data`, `game/tests`, `tools/`, `data/`, `docs/`
- [ ] `.gitignore` for Godot (`.godot/`), Python, `data/raw/` and `out/`
- [ ] `Makefile` with empty targets `map`, `test`, `shot`, `web`, `apk` and a `help` target
- [ ] `docs/DECISIONS.md` with ADR-001: GDScript and the Compatibility renderer

**How to test:** `godot --headless --path game --quit` exits without errors.

**Out of scope:** export, tests, map work.
EOF
)"

issue "[M0-2] Install GUT and run make test headless" "M0 Foundation" "setup" "$(cat <<'EOF'
**Goal:** tests run headless from the terminal.

**Acceptance criteria**
- [ ] GUT as an addon in `game/addons/gut` (version matching our Godot version, recorded in DECISIONS)
- [ ] One example test in `game/tests/`
- [ ] `make test` runs pytest (`tools/`) and GUT headless, and exits non-zero on a failing test

**How to test:** `make test` is green. Break a test on purpose and check that `make test` fails.

**Out of scope:** real game logic.
EOF
)"

issue "[M0-3] Headless Android export on gemstone (make apk)" "M0 Foundation" "setup" "$(cat <<'EOF'
**Goal:** build a debug APK without a GUI that installs and starts on the tablet.

**Acceptance criteria**
- [ ] OpenJDK 17, Android SDK (command-line tools, not a distro package), export templates for the exact Godot version
- [ ] Debug keystore created; paths set in Godot editor settings (not in the repo)
- [ ] `export_presets.cfg` with an Android preset (arm64)
- [ ] `make apk` produces `out/project-zero.apk`
- [ ] Short setup notes in `docs/SETUP.md` so this can be redone after a reinstall

**How to test:** Lars installs the APK on the tablet (via `tailscale serve` or Taildrop) and the app starts with an empty scene.

**Out of scope:** release signing, Play Store.

> The most error-prone issue. Do it before travelling, with the tablet at hand.
EOF
)"

issue "[M0-4] make shot: screenshot under Xvfb" "M0 Foundation" "setup" "$(cat <<'EOF'
**Goal:** the agent can see what the game renders.

**Acceptance criteria**
- [ ] `make shot` starts the main scene under Xvfb (`xvfb-run`), waits a few frames and saves `out/shot.png`
- [ ] Optional argument for another scene or camera position (e.g. `make shot SCENE=res://view/map_view.tscn`)
- [ ] A timeout so the command never hangs

**How to test:** `make shot` produces a PNG of at least 1280×800; the agent looks at it.

**Out of scope:** video, multiple screenshots.
EOF
)"

issue "[M0-5] make web and serve via Tailscale" "M0 Foundation" "setup" "$(cat <<'EOF'
**Goal:** quick testing in the tablet's browser without installing an APK.

**Acceptance criteria**
- [ ] Web preset in `export_presets.cfg`
- [ ] `make web` exports to `out/web/`
- [ ] `docs/SETUP.md` explains how to serve it with `tailscale serve` (including any required headers)

**How to test:** Lars opens the URL on the tablet and sees the empty scene.

**Out of scope:** public hosting.
EOF
)"

issue "[M1-6] build_map.py: load Natural Earth and filter to Western Europe" "M1 Tappable map" "tools" "$(cat <<'EOF'
**Goal:** the base of the map pipeline.

**Acceptance criteria**
- [ ] `tools/build_map.py` using geopandas/shapely; dependencies in `tools/requirements.txt`
- [ ] Downloads Natural Earth 10m admin-1 to `data/raw/` if missing
- [ ] Filters by a country list in `data/regions.yaml` (start: NL, BE, LU, FR, DE, GB, IE, CH, AT, DK)
- [ ] Projects to a fixed projection (recorded in DECISIONS)
- [ ] pytest on fake polygons for filtering and projection

**How to test:** `make test` is green. `make map` logs the number of provinces per country.

**Out of scope:** rasterising, neighbours.
EOF
)"

issue "[M1-7] Rasterise to provinces.png with ID encoding" "M1 Tappable map" "tools" "$(cat <<'EOF'
**Goal:** the ID bitmap the whole map runs on.

**Acceptance criteria**
- [ ] ID = R + G×256, B = 0. ID 0 = no land / sea
- [ ] Rasterise without anti-aliasing (e.g. `rasterio.features.rasterize`) at a configurable width (start: 4096)
- [ ] Validation: every province ID is present, no unknown colours, warn on provinces smaller than N pixels
- [ ] Lossless PNG written to `game/data/provinces.png`

**How to test:** pytest with a fake raster of three squares. `make map` succeeds.

**Out of scope:** sea zones (later).
EOF
)"

issue "[M1-8] Compute neighbours" "M1 Tappable map" "tools" "$(cat <<'EOF'
**Goal:** the neighbour graph for movement and borders.

**Acceptance criteria**
- [ ] Neighbours via shapely `touches`, plus a small buffer for narrow rivers and slivers
- [ ] Manual extra links (e.g. Channel, Øresund) from `data/overrides.yaml`
- [ ] Tests: neighbours are symmetric and no province lists itself

**How to test:** pytest is green. North Brabant neighbours Belgium, Gelderland and South Holland.

**Out of scope:** sea zones.
EOF
)"

issue "[M1-9] Write provinces.json and preview.png" "M1 Tappable map" "tools,data" "$(cat <<'EOF'
**Goal:** the data Godot reads, plus a check image.

**Acceptance criteria**
- [ ] `game/data/provinces.json` following the schema in `docs/PLAN.md` §4 (id, name, country_1939, type, centroid, neighbours; city and terrain may be empty for now)
- [ ] `out/preview.png` with each province in a random but stable colour and thin black borders
- [ ] Deterministic: two runs produce identical files

**How to test:** the agent looks at `out/preview.png` and adds it to the PR.

**Out of scope:** real country colours (M2).
EOF
)"

issue "[M1-10] MapView: show the map with an ID shader" "M1 Tappable map" "view" "$(cat <<'EOF'
**Goal:** the province map visible in Godot.

**Acceptance criteria**
- [ ] `ProvinceIndex` (in `sim/` or `data/`, no nodes) loads `provinces.json`
- [ ] `MapView` scene with a Sprite2D or TextureRect showing `provinces.png` (filter off, no mipmaps)
- [ ] The shader decodes the ID and gives each province a debug colour hashed from its ID
- [ ] GUT tests for ID decoding and loading ProvinceIndex

**How to test:** `make shot` shows Western Europe in per-province colours.

**Out of scope:** camera, tapping, borders.
EOF
)"

issue "[M1-11] Camera: pinch zoom and drag" "M1 Tappable map" "view" "$(cat <<'EOF'
**Goal:** move smoothly across the map on a tablet.

**Acceptance criteria**
- [ ] One-finger drag, two-finger pinch zoom; mouse wheel for desktop
- [ ] Min/max zoom and limits so you can't scroll off the map
- [ ] Zoom centres on the point between the fingers
- [ ] No per-frame allocations in input handling

**How to test:** Lars tests on the tablet (APK or web); panning and zooming feel smooth.

**Out of scope:** inertia/momentum (can come later).
EOF
)"

issue "[M1-12] Tapping: select a province and show its name" "M1 Tappable map" "view" "$(cat <<'EOF'
**Goal:** a tap on the map resolves to the right province.

**Acceptance criteria**
- [ ] CPU copy of `provinces.png` as an `Image`; the tap is converted to pixel coordinates via the camera
- [ ] `get_pixel` gives the ID, ProvinceIndex gives the data
- [ ] A tap is distinguished from a drag (pixel or time threshold)
- [ ] A simple panel shows the name and country
- [ ] GUT test for screen-to-map-pixel conversion at several zoom levels

**How to test:** tapping Utrecht shows "Utrecht", also when zoomed in.

**Out of scope:** final panel design.
EOF
)"

issue "[M1-13] Province borders in the shader" "M1 Tappable map" "view" "$(cat <<'EOF'
**Goal:** thin borders between provinces, as in Call of War.

**Acceptance criteria**
- [ ] The shader compares the ID with neighbouring texels and draws a border on a difference
- [ ] Border width stays roughly constant on screen across zoom levels
- [ ] Coastlines (land next to ID 0) get their own style

**How to test:** `make shot` zoomed in and out; borders visible everywhere, no gaps.

**Out of scope:** thick country borders (M2), smooth borders.
EOF
)"

issue "[M2-14] countries.json and 1939 owners" "M2 Countries and ownership" "data" "$(cat <<'EOF'
**Goal:** who owns what at the 1939 start.

**Acceptance criteria**
- [ ] `game/data/countries.json`: tag, name, colour (matching Political Overlay), capital province
- [ ] 1939 corrections in `data/overrides.yaml` for Western Europe (e.g. Austria part of Germany, Alsace-Lorraine part of France, Saarland)
- [ ] Validation: every land province has a valid owner

**How to test:** pytest is green. `out/preview.png` in country colours.

**Out of scope:** Eastern Europe.
EOF
)"

issue "[M2-15] Owner LUT, country colours and thick country borders" "M2 Countries and ownership" "view,sim" "$(cat <<'EOF'
**Goal:** a political map that looks like Call of War.

**Acceptance criteria**
- [ ] `owner`/`controller` per province in the state (sim, tested with GUT)
- [ ] Owner LUT texture (one texel per province) used by the shader for the country colour
- [ ] Thick border where the owner differs, thin border within a country
- [ ] A change updates only the affected texel

**How to test:** `make shot` shows Western Europe in country colours.

**Out of scope:** stripes for occupation.
EOF
)"

issue "[M2-16] Highlight the selected province" "M2 Countries and ownership" "view" "$(cat <<'EOF'
**Goal:** clear feedback on a tap.

**Acceptance criteria**
- [ ] The selected ID is passed to the shader as a uniform
- [ ] The province lights up (brighter plus an outline); tapping the sea or the same province clears the selection

**How to test:** Lars taps on the tablet; the selection is clearly visible and responds instantly.

**Out of scope:** multi-select.
EOF
)"

issue "[M2-17] Striped occupation and a 'change owner' debug button" "M2 Countries and ownership" "view,sim" "$(cat <<'EOF'
**Goal:** make occupation visible, as in Call of War.

**Acceptance criteria**
- [ ] A second LUT channel: controller ≠ owner gives diagonal stripes in the occupier's colour
- [ ] A debug button (debug builds only) transfers the selected province to a chosen country
- [ ] Goes through a command in `sim/` (`SetControllerCommand`), with a GUT test

**How to test:** Lars changes a province's owner on the tablet; it shows instantly, without reloading.

**Out of scope:** actual combat.
EOF
)"

issue "[M2-18] Cities and labels with a zoom threshold" "M2 Countries and ownership" "view,data" "$(cat <<'EOF'
**Goal:** cities and names like on a staff map.

**Acceptance criteria**
- [ ] Cities (name, position) in `provinces.json`; source recorded in DECISIONS (e.g. Natural Earth populated places)
- [ ] Capitals always visible; other cities and province names past a zoom threshold
- [ ] Labels avoid overlapping and stay readable on the tablet

**How to test:** `make shot` at two zoom levels.

**Out of scope:** city buildings, production.
EOF
)"

issue "[M2-19] 'Political Overlay' style: paper texture and palette" "M2 Countries and ownership" "style,view" "$(cat <<'EOF'
**Goal:** the chosen WW2 look: dark paper, strong country colours, ink borders.

**Acceptance criteria**
- [ ] A subtle paper/noise texture over land and sea in the shader
- [ ] Country and border colours tuned together, with enough contrast
- [ ] A sea style that makes the land stand out

**How to test:** screenshots in the PR. Lars approves the style on the tablet; expect a few feedback rounds.

**Out of scope:** UI/HUD style.
EOF
)"

echo "Done."
