# Project Zero – plan for the province map and the foundation

> Working title: Project Zero (may change). An offline single-player WW2 strategy game for Android tablets, built in Godot 4. Inspired by Call of War / Supremacy 1942 and Hearts of Iron 4.

## 1. Pace and approach

Build one milestone at a time. M0–M3 are written out as issues. Later milestones stay epics until the milestone before them works.

The map carries the biggest technical risk. It also fixes the data model (provinces, neighbours, owner) that the rest of the game is built on. If units or economy come first, they rest on a foundation that will still change.

Workflow:

1. One GitHub repo, `project-zero`, holding this plan (`docs/PLAN.md`) and a `CLAUDE.md` for the agent.
2. Issues per milestone. Each issue fits in one agent session (1–3 hours) and has acceptance criteria and a test.
3. A reviewer subagent checks every PR; the agent merges when it passes. Lars tests on the tablet and reviews anything about look and feel.
4. After each milestone: play it for fifteen minutes and adjust the plan. Only then write the next issues.

## 2. References

Almost every grand strategy project in Godot is built on the same idea: a bitmap where each colour is one province, plus a shader that colours the map. This is the Paradox technique from EU4/HOI4.

| Project | What it shows | What we take from it |
| --- | --- | --- |
| Call of War / Supremacy 1942 (Bytro) | Provinces are the unit of ownership and production. Occupied non-core provinces take a 75% production penalty and are drawn with stripes. Cities are special provinces | Game model: core vs occupied, cities separate, stripes in the shader |
| https://github.com/Vercix/godot-grand-strategy-map | Godot 4: province BMP → compute shader → lookup texture → map shader | Reference for the shader chain |
| https://godotengine.org/asset-library/asset/4442 (GS Map Editor, MIT) | EU4 province data, smooth borders via an HQX shader | Ideas for smooth borders |
| https://tycro-games.github.io/posts/Creating-a-basic-Grand-Strategy-renderer-inspired-by-Europa-Universalis-4 | Borders and map modes | Background reading for the shader work |
| https://bdshrk.github.io/portfolio/map-game | Map built from files at runtime, factories, game speeds, Dijkstra | Shows this path works in Godot |
| https://projects.cs.ut.ee/province-map-builder | Godot plugin that turns a map image into a region map | Fallback if the Python pipeline disappoints |

The Call of War look comes from a few things: thick country borders, thin province borders, flat country colours, striped occupied territory, and names on the map. A single shader can draw all of it. The colours are now a wash over an old paper map (ADR-049).

## 3. Map architecture in Godot 4

```
Build time (Python, gemstone)       Files in the repo            Runtime (Godot on the tablet)
Natural Earth admin-1 + fixes   →   provinces.png (ID colour) →  Map shader (colour, borders, stripes)
build_map.py                    →   provinces.json            →  ProvinceIndex → Owner LUT → shader
                                                                 Tap handling → ProvinceIndex
```

- **Colours:** the shader reads the ID under each pixel and looks up the owner in a *province LUT*, a small texture with one column per province: row 0 the owner, row 1 the controller. A conquest changes one texel. The big map texture never changes.
- **Borders:** the shader compares a pixel's ID with its neighbours. A different ID gets a thin border, and a thick one if the owner differs too.
- **Occupation:** where the LUT's controller row differs from the owner row, the shader draws diagonal stripes in the controller's colour.
- **Selection:** the shader gets the selected ID as a uniform and highlights that province.
- **Tapping:** keep a CPU copy of `provinces.png` as an `Image`. Convert the tap to map coordinates, then `get_pixel` gives the ID.
- **Camera:** `Camera2D` with pinch zoom, drag, and limits at the map edges.
- **Names:** printed on the map, with place, angle and size from the JSON, worked out at build time (ADR-040). Country names show far out, province names closer in.

Early decisions:

1. **ID encoding:** ID = R + G×256, room for 65,536 provinces. Use a lossless PNG with filtering and mipmaps off.
2. **Resolution:** Europe at about 4096×2048. For the world, split into tiles later or go 8192 wide, but only after a memory test on the tablet.

No compute shader is needed. A LUT plus a fragment shader is enough, and it works on the Compatibility renderer.

## 4. Data pipeline

| Source | Content | Licence | Use |
| --- | --- | --- | --- |
| Natural Earth 10m admin-1 | States and provinces worldwide, modern de facto borders | Public domain | Base data |
| Natural Earth 10m land, lakes, rivers, towns | The ground under the countries (ADR-049) | Public domain | `ground.webp` |
| NOAA ETOPO 2022 | Heights and sea depth (ADR-049) | Public domain | `ground.webp` |
| https://github.com/aourednik/historical-basemaps | Country borders by year (including 1938) | GPL-3.0 | Visual reference only, do not ship |

The 1939 map needs manual corrections: Poland, the Baltic states, Austria, Sudetenland, Alsace-Lorraine and the colonies.

Steps of `tools/build_map.py`:

1. Load admin-1 with geopandas and filter to the region.
2. Apply corrections from `data/overrides.yaml`: merges, splits, 1939 owners.
3. Load sea zones from `data/sea_zones.geojson`.
4. Project (Miller or equirectangular) and simplify while keeping the topology intact.
5. Compute neighbours with shapely (`touches` plus a small buffer) and add the sea connections from the overrides.
6. Rasterise to `provinces.png` without anti-aliasing.
7. Validate: every ID is present, there are no orphan pixels, and neighbours are symmetric. The script fails on any error.
8. Write `provinces.json` and a `preview.png` in country colours.

```json
{
  "id": 412,
  "adm1_code": "NLD-3483",
  "name": "North Brabant",
  "country_1939": "NLD",
  "type": "land",
  "terrain": "plains",
  "city": { "name": "Eindhoven", "x": 1830, "y": 912 },
  "centroid": [1822, 905],
  "label": { "at": [1771.5, 913.0], "angle": -10, "size": 24 },
  "neighbours": [408, 411, 415, 9001],
  "borders": [0.46, 0.5, 0.63, 0.39],
  "crossings": [{ "to": 9001, "at": [1776, 875] }],
  "resources": { "manpower": 1.0, "steel": 3 },
  "factory": true
}
```

The script gets pytest tests on small fake polygons, so TDD works without loading the whole world.

## 5. Game architecture

Game rules live in pure GDScript classes (`RefCounted`, no nodes). The view only listens to events. GDScript is used rather than C#: faster iteration, no extra build step, and a simple Android export.

- **GameState:** provinces, countries, units, the date and the RNG seed. It serialises to JSON, which doubles as the save game.
- **Commands:** every action is an object (`MoveUnitCommand`, `BuildCommand`) that is validated, then applied. The player and the AI use the same commands.
- **Fixed tick:** one tick is one hour of game time. Speed (pause, ×1–×5) only sets the ticks per second. A fixed seed keeps everything deterministic.
- **Events:** each tick and command reports what changed as a list of small dictionaries, such as `{"type": "owner_changed", "province": 12}` or `{"type": "unit_arrived", "unit": 3}`, through one `GameState.events` signal (ADR-016). The view updates only what changed.
- **Pathfinding:** `AStar2D` over the neighbour graph, weighted by terrain cost.

```
game/
  sim/    # GameState, commands, tick, rules — no Node, no scene
  view/   # MapView, shader, camera, unit sprites
  ui/     # HUD, province panel, menus
  data/   # provinces.png, provinces.json, countries.json
  tests/  # GUT tests, mostly for sim/
```

Tests run headless with GUT. Everything in `sim/` starts with a failing test. For `view/`, a smoke test and a screenshot are enough.

## 6. Repo and agent workflow

```
project-zero/
  CLAUDE.md
  docs/PLAN.md
  docs/DECISIONS.md
  tools/              # build_map.py + pytest
  data/raw/           # Natural Earth and ETOPO downloads (git-ignored)
  data/overrides.yaml
  game/               # Godot project
  Makefile
```

| Command | Does |
| --- | --- |
| `make map` | Pipeline: PNG, JSON, previews (countries and terrain) |
| `make test` | pytest and GUT headless |
| `make shot` | Screenshot under Xvfb to `out/` |
| `make web` | Web export to `out/web/` (view via `tailscale serve`) |
| `make apk` | Debug APK to `out/project-zero.apk` |

The cycle for each issue:

1. The agent picks the next open issue (CLAUDE.md rule 11), or Lars points to one.
2. The agent creates a branch and works test-first.
3. The agent opens a PR with a screenshot and test steps.
4. The reviewer subagent reviews. Lars tests on the tablet when the PR changes what he sees.
5. The agent merges after review, or Lars merges when the PR waits on him. Feedback goes in PR comments or new issues.

## 7. Milestones

| Milestone | Scope | Gate |
| --- | --- | --- |
| M0 Foundation | Repo, Godot project, Makefile, tests, APK export on gemstone | An empty app runs on the tablet |
| M1 Tappable map | Western Europe from the pipeline, pan/zoom, tap shows the name | Lars thinks it looks like Call of War |
| M2 Countries and ownership | Country colours, thick country borders, cities, striped occupation | A province visibly changes owner |
| M3 Units (epic) | GameState, tick with pause and speed, units move via A* | A division walks from Amsterdam to Paris |
| M4 War and economy (epic) | Combat, conquest, production | You can conquer a country |
| M5 AI and saves (epic) | Simple AI, save and load | A full game against the AI |
| M6 Fronts and terrain | Armies, front lines, attack plans, terrain, unit and battle graphics | As the Netherlands, plan a campaign against Belgium and win it |
| M7 Living war (epic) | The AI attacks, countries join along historical lines, news, objectives (#111), more unit types, buildings | You have to defend yourself |
| M8 Long campaign (epic) | Hearts of Iron elements: research, sea zones, air force, a bigger map | A 1939 campaign that lasts many sessions |

### M3 plan

| Issue | Layer | Depends on |
| --- | --- | --- |
| #55 Province positions in km | tools | – |
| #56 GameState replaces WorldState | sim | – |
| #57 Game clock: pause and speeds, date in the HUD | ui | #56 |
| #58 Routes with A* over the neighbour graph | sim | #55 |
| #59 Divisions and MoveUnitCommand | sim | #56, #58 |
| #60 Unit counters on the map | view | #59 |
| #61 Order a move: select a unit, tap a destination | view, ui | #60 |

Data and rules first, then the view. #55, #56, #58 and #59 are test-first in `tools/` or `sim/`, need no tablet check and merge on review; #57, #60 and #61 change what Lars sees and wait for him. The sim chain never waits on a tablet check, so the agent can keep going while Lars tests. #56 also brings PLAN §5's event naming in line with its event dictionaries. The gate is #61's test: a Dutch division walks from Amsterdam to Paris.

### M4 plan

| Issue | Layer | Depends on |
| --- | --- | --- |
| #78 1939 scenario: wars and starting divisions | data, sim | – |
| #79 Choose your country at the start | ui, sim | #78 |
| #80 Routes respect borders | sim | #78 |
| #81 Unit types and strength | data, sim | – |
| #82 Combat: battles between divisions | sim | #80, #81 |
| #83 Conquest and capitulation | sim | #82 |
| #84 Battles on the map | view | #82, #83 |
| #85 Province resources and factories | tools | – |
| #86 Daily income and the resource bar | sim, ui | #78, #79, #85 |
| #87 Production: build divisions in factories | sim, ui | #79, #81, #83, #86 |

The design is in ADR-018 (combat), ADR-019 (resources and factories) and ADR-020 (one player country). The sim issues and #85 are test-first and merge on review. #79, #84, #86 and #87 change what Lars sees and wait for him. The gate is #87's test: as Germany, build divisions and conquer the Netherlands.

### M5 plan

| Issue | Layer | Depends on |
| --- | --- | --- |
| #107 AI: defend the borders | sim | – |
| #106 AI: counterattack enemies that come close | sim | #107 |
| #108 AI: production | sim | #107 |
| #109 Daily autosave and Continue | sim, ui | – |
| #100 Victory and defeat | sim, ui | #109 |
| #110 Balance pass and the M5 gate | data, sim | all |

The design is in ADR-021. The AI issues are test-first in `sim/` and merge on review. #109 and #100 change what Lars sees and wait for him. The gate is #110's test: as Germany, beat Poland, France and Britain (over the Channel link at Kent) against an AI that defends, builds and counterattacks, with a break in between using Continue.

### M6 plan

Lars's verdict on the M5 gate, played as the Netherlands: it works, but it is the same move over and over (build divisions, attack, watch a bar drop). Working out where to attack and how to set up the front was the fun part, and the game has no tools for it. So planning, terrain and graphics come before a bigger map. The style stays Call of War for now, with room for Hearts of Iron elements and its long campaigns.

| Issue | Layer | Depends on |
| --- | --- | --- |
| #122 Every country can keep building | data, sim | – |
| #123 Terrain per province | tools | – |
| #124 Terrain changes combat and speed | sim, ui | #123 |
| #132 Select and order several divisions | sim, ui | – |
| #125 Armies: command divisions as a group | sim, ui | #132 |
| #126 Front lines | sim, ui | #125 |
| #127 Attack plans: which provinces, in what order | sim, ui | #126 |
| #128 Battle panel and odds | ui, sim | #124, #132, #127 |
| #129 Draw the terrain on the map | view | #123 |
| #102 Unit and battle graphics | view | – |
| #130 Balance pass and the M6 gate | data, sim | all |

The design is in ADR-022. The agent works in the order of this table, not by issue number. #122 and #123 merge on review. The others change what Lars sees and wait for him. The gate is #130's test: as the Netherlands, form an army, give it the Belgian border as its front, and carry out a plan through Antwerp, Brussels and West Flanders until Belgium capitulates.

`scripts/create_issues.sh` creates the M0–M2 issues. Issue M0-3 (Android export) is the most error-prone, so do it before travelling.

## 8. Risks

| Risk | Mitigation |
| --- | --- |
| Admin-1 doesn't match Call of War scale | Merge and split via `overrides.yaml`; start with Western Europe |
| 1939 borders are wrong | One correction issue per country |
| Jagged borders when zoomed in | Pixel-perfect first; HQX or a distance field later |
| Texture memory on the tablet | Start at 4096 wide, measure on the device, add tiles only when needed |
| Agent works outside scope | Small issues, scope rule in CLAUDE.md, reviewer subagent before every merge |
| Map data licensing | Ship public domain only: Natural Earth and ETOPO 2022 |

## 9. Open decisions

- [ ] Starting region: Western Europe (recommended) or all of Europe?
- [x] Province scale: about equal area, merged and split within each country (ADR-010, #33).
- [x] Time model: real time with pause, one game hour per tick (ADR-014).
- [ ] Repo: private on a personal account, or in an organisation?
