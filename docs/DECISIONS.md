# Decisions

## ADR-001: GDScript and the Compatibility renderer

**Context:** The game targets Android tablets and is built by an agent on a headless server.

**Decision:** Write all game code in GDScript (not C#) and use the Compatibility (OpenGL) renderer.

**Consequences:** No .NET build step and a simple Android and web export. Compatibility runs on more tablets and in the browser, and the map shader (LUT + fragment shader) needs nothing more. No compute shaders.

## ADR-002: Toolchain in Docker

**Context:** gemstone should stay free of project dependencies (Godot, export templates, Android SDK, Python geo libraries).

**Decision:** All tooling runs in the `project-zero-dev` image (`docker/Dockerfile`). Make targets call `docker run` with the host user ID and the repo mounted at `/work`. Godot is pinned to 4.8-stable via `GODOT_VERSION`.

**Consequences:** The host needs only Docker, make and git. Rendering (`make shot`, M0-4) will use Mesa software rendering under Xvfb in the container, the same as on a GPU-less host. Later issues extend the image rather than installing on the host. Upgrading Godot means bumping one build arg and rebuilding.

## ADR-003: The agent merges its own PRs after review

**Context:** Lars works from a tablet, often while travelling, and wants the agent to keep moving through issues without waiting for every merge.

**Decision:** Every PR is reviewed by the `reviewer` subagent (`.claude/agents/reviewer.md`). The agent squash-merges once `make test` passes and the verdict is **Ready to merge**. PRs that ask Lars a question or change how the game looks or feels wait for him.

**Consequences:** Faster progress, but the only gates are the reviewer and a local `make test`. Until M0-2, `make test` is empty, so the reviewer is the only gate. There is no CI and no branch protection (private repo on a free plan), so nothing on GitHub enforces either. Lars catches problems afterwards on the tablet and files them as issues.

The agent also picks up the next issue on its own (CLAUDE.md rule 11). It stops at the end of each milestone until Lars closes the GitHub milestone, so the plan can be adjusted before the next one starts.

## ADR-004: GUT 9.7.1 for tests

**Context:** Tests in `game/` need to run headless against Godot 4.8.

**Decision:** Vendor GUT 9.7.1 in `game/addons/gut`. The 9.7 line is the one for Godot 4.7 and later; 9.6 targets older versions. pytest comes from Debian's `python3-pytest` in the Docker image.

**Consequences:** Upgrading Godot may require a matching GUT release; check GUT's release notes when bumping `GODOT_VERSION`. GUT skips test scripts that fail to parse and still reports success, so `make test` also fails on any `SCRIPT ERROR` in the GUT log.

## ADR-005: Android export configured by environment, keystore in a volume

**Context:** M0-3 needs the SDK, JDK and debug keystore known to Godot without putting machine paths or keys in the repo.

**Decision:** The image sets `ANDROID_HOME` and `JAVA_HOME`, which Godot uses when its editor settings are empty. The Makefile passes the debug keystore through Godot's `GODOT_ANDROID_KEYSTORE_DEBUG_*` variables. The keystore is created once in the Docker volume `project-zero-keys`. Only a prebuilt APK is exported (no Gradle build), so the image needs no NDK.

**Consequences:** No editor settings file to maintain, and rebuilding the image keeps the signing key. Losing the volume means uninstalling the app on the tablet once. A Gradle build (plugins, custom manifest) would need the NDK and more SDK packages.

## ADR-006: PR screenshots on an orphan `shots` branch

**Context:** View PRs need a screenshot (CLAUDE.md rule 3), and `gh` cannot upload images to a PR.

**Decision:** Commit screenshots to the orphan branch `shots` as `pr-<nr>/<name>.png` and link them from the PR body with `?raw=true`.

**Consequences:** Images render in the PR for anyone signed in to the repo. `main` and its history stay free of binaries. The `shots` branch grows forever; prune old folders if it ever gets large.

## ADR-007: Web export without threads

**Context:** Godot's threaded web build needs `SharedArrayBuffer`, which needs COOP/COEP headers. `tailscale serve` cannot set response headers.

**Decision:** Export the web build with `variant/thread_support=false` (the `web_nothreads_*` templates).

**Consequences:** It runs from any static file server, including `tailscale serve`. Audio mixes on the main thread, which can crackle under load; fine for testing. The APK is the real target, so this affects only quick browser checks.

## ADR-008: Miller projection for the map

**Context:** `build_map.py` needs one fixed projection before rasterising. PLAN §4 suggests Miller or equirectangular.

**Decision:** Project to Miller cylindrical (`ESRI:54003`). Python dependencies are pinned in `tools/requirements.txt` and installed in a venv in the Docker image; pyproj stays at 3.7.2 because the image's Python is 3.11.

**Consequences:** North–south shapes look closer to the familiar atlas map than equirectangular, without Mercator's blow-up of Scandinavia. Miller is defined for the whole world, so M8 can reuse it. Distances and areas are not true, so game rules must use the neighbour graph, not pixel distances.

## ADR-009: Province IDs follow Natural Earth's adm1_code order

**Context:** `provinces.png` encodes one ID per province (R + G×256). Saves, the owner LUT and `provinces.json` all refer to these IDs, so they must not shuffle between runs.

**Decision:** Sort the kept provinces by Natural Earth's `adm1_code` and number them 1..N. ID 0 is sea or no land. The source zip is pinned by checksum (#34), and the PNG is imported lossless, without mipmaps and with 3D detection off, so Godot reads the exact IDs.

**Consequences:** The same data always gives the same IDs. Adding a country, or merging and splitting provinces (#33), renumbers the provinces after it. That is fine before there are saves; once saves exist, a change needs a migration or stable IDs from `overrides.yaml`.

## ADR-010: Provinces of about equal area

**Context:** Natural Earth admin-1 is very uneven: Great Britain had 232 provinces against Germany's 16, a size spread of more than 20,000×. If provinces count for production or capture, the map itself decides the balance (#33).

**Decision:** `build_map.py` balances provinces in Mollweide (equal-area) to `province_area_km2` in `data/regions.yaml` (7,000 km², about France's département size).
- **Merge:** a province under half the target merges into its smallest neighbour of the same country; islands merge into the nearest one. Provinces are never merged across a country border, so Luxembourg stays one province.
- **Split:** a province over 1.5× the target has its mainland cut into about equal pieces, as a centroidal Voronoi partition started from its largest cities. The cut borders wobble with a fixed sum of sine waves, so they look like real borders. Islands join the nearest piece, and stray bits move to the neighbour they border.
- **Names:** pieces are named after their largest city, from Natural Earth populated places (pinned by checksum). A merged province with a city of 1 million or more is named after that city.
- **Overrides:** codes in `overrides.yaml` follow the merges, and a split code resolves to the piece nearest the other end of the link.
- **IDs:** split pieces get codes `<adm1_code>-<n>`, so ADR-009's ordering still holds.

**Consequences:**
- About 230 provinces, with the middle 80% between 4,300 and 8,100 km².
- Small countries get few provinces. Lars accepts that they are harder to play; starting resources can compensate later.
- Split borders inside German states are generated: wavy and plausible, but not historical. They are made at build time, so they cost nothing at runtime.
- Rural pieces without a Natural Earth city are named after a place listed by hand in `overrides.yaml` (`places`), usually their largest town (#53). The build stops when a piece has no name of its own, so a new `province_area_km2` may need new places.

## ADR-011: 1939 owners and capitals
**Decision:** a province's 1939 owner is its Natural Earth country (`adm0_a3`), unless `owners_1939` in `data/overrides.yaml` maps it to another. A key there is a country (Austria → Germany) or an adm1_code (Lower Silesia → Germany); an adm1_code wins over its country, split pieces follow their original code, and a key that matches nothing stops the build. Countries, names and colours live in `data/countries.yaml`. A country's capital is the province holding Natural Earth's capital city. The build fails if an owner is unknown, a country has no provinces, or a country does not own its capital.

**Consequences:**
- 1939 borders that cut through today's provinces are approximated by whole provinces: Danzig and East Upper Silesia (Bytom) show as Polish, and Zaolzie (Polish from 1938) as German.
- Colours come from the Political Overlay palette in `data/countries.yaml` (#19).

## ADR-012: Country borders follow the owner
**Decision:** the thick country border is drawn where owners differ, not controllers. Occupied land shows stripes in the occupier's colour, but no thick line around it.

**Consequences:** the front line is not drawn by the map; units will show it later. This matches Call of War.

## ADR-013: Cities and labels
**Decision:** each province's city in `provinces.json` comes from Natural Earth populated places (public domain, pinned by checksum), with English names (`name_en`), as are province names (admin-1 `name_en`, fixed where wrong in `overrides.yaml` `names`): in a capital province the owner's capital, elsewhere the largest city inside. Province names sit at the province's centroid when it lies well inside, else at the point furthest from the edges. How names are drawn is ADR-040; city names no longer show.

**Consequences:** about a third of the provinces have no Natural Earth city. A coastal city whose point falls just outside the land polygon is missed too.

## ADR-014: Real time with pause
**Decision:** the game runs in real time with pause, like Call of War and Hearts of Iron. One tick is one game hour, starting 1 September 1939, 00:00. Speeds are pause and ×1 to ×5, where ×1 is one game day per real minute. Infantry marches 40 km per game day.

**Consequences:**
- The simulation advances in whole ticks, so it stays deterministic and testable; speed only changes how many ticks run per real second.
- Orders can be given while paused, which keeps a touch screen comfortable.
- Amsterdam to Paris, about 455 km between the cities along the neighbour graph, takes about 11.5 game days: about 11.5 minutes at ×1, under 2.5 at ×5. A whole war (1939–1945, about 2,100 days) would take about 7 real hours at ×5; faster speeds can come later if that feels slow.

## ADR-015: Province positions in kilometres
**Decision:** each province gets `position_km` in `provinces.json`: its city when it has one, else its label point, projected to ETRS89 Lambert Azimuthal Equal-Area (EPSG:3035) in km. Routes (A*) and marching use straight lines between these points.

**Consequences:**
- Distances are within a few percent of the real ones across Europe; Amsterdam to Paris comes out at 429 km.
- Units stand on the city, where a player expects them, and march city to city.
- EPSG:3035 is made for Europe. When the map grows to the world (M8), distances need a global approach, such as great-circle distances.

## ADR-016: Events as dictionaries through one signal
**Decision:** `GameState` reports every change through one signal, `events(list)`, carrying dictionaries with a `type` and the IDs involved, such as `{"type": "controller_changed", "province": 300}`. `tick()` also returns its list, for tests. The save is `to_dict()` as JSON with full-precision floats; map data is not in it and is passed back in on load.

**Consequences:**
- The view has one entry point (`MapView._on_events`) and uploads the LUT once per emitted list. A command emits its own list; `tick()` collects everything its rules change into one list, so a tick uploads once however many provinces change.
- Dictionaries are JSON-friendly and need no class per event type; the price is no type checking on event fields, so tests check the exact dictionaries.
- JSON turns ints into floats and int keys into strings, so `from_dict` converts them back.

## ADR-017: A new order starts after the current leg
**Decision:** a unit always stands in one province or marches one leg toward the next. A new order mid-leg starts from the province it is heading to: it finishes the leg, keeping its progress, then follows the new route. A unit that stands still starts from its own province.

**Consequences:**
- No marching is thrown away and units never jump back on the map; the view can always draw a unit on its leg.
- Turning round mid-leg takes the time to finish the leg and walk back. In M4 that means no instant retreat out of a fight, which matches how real marching columns behave.
- A marching unit can't stop halfway; the nearest stop is the end of its current leg.

## ADR-018: Call of War-style combat
**Decision:** battles grind on hour by hour, as in Call of War. A unit whose next leg leads into a province holding enemy units stops at the border and attacks. Each tick, each unit deals damage by the formula below, and each side's damage is spread evenly over the other side's units. The random factor, between 0.8 and 1.2, is drawn from GameState's seeded generator once per side per tick, attackers first. Defenders get a ×1.25 bonus on defence (they are dug in). A unit at 0 strength is destroyed. When the defenders are gone, the attackers move in and take control. A country capitulates when its enemies together control its capital and at least half of its provinces. Its provinces pass to their controllers, and the rest pass to whoever holds the capital.

Starting values, to be tuned on the tablet:

| Type | Speed | Target (ADR-032) | Attack per hour: soft / armoured | Defence | Strength |
| --- | --- | --- | --- | --- | --- |
| Infantry | 40 km/day | soft | 4 / 3 | 4 | 100 |
| Armour | 60 km/day | armoured | 8 / 6 | 3 | 100 |

Damage one unit deals per hour = attack against the target's kind × strength/100 × random factor × 4 ÷ the target's defence (× 1.25 when the target defends). Two full infantry divisions: the defender loses about 3.2 strength per hour and the attacker 4, so the attacker is worn out after about 1.5–2 days while the defender keeps about 40 strength, and an attack needs more or stronger divisions. Two armour divisions take a province held by one infantry division in about 9 hours. Units recover 1 strength per 6 hours in their own controlled ground when not in battle. Starting divisions per country (`data/scenario_1939.yaml`) are 1939 armies scaled down to a playable handful, roughly one counter per 5–10 real divisions.

**Consequences:**
- Battles take hours to days, so the player can react, reinforce or break off, which is the core of Call of War.
- The random factor uses GameState's seed, so a battle is the same on every replay.
- Terrain modifiers are in ADR-022. Retreat and air support come later.
- Since ADR-030 the attackers that win first march from the border to the city, and take control when they arrive.

## ADR-019: Three resources and factory provinces
**Decision:** countries collect manpower, steel and oil, credited once per game day.
- **Manpower** comes from every province, from its population.
- **Steel** comes from the historic heavy-industry regions: the Ruhr, Saarland, Silesia, Lorraine, Wallonia, the British Midlands and North, South Wales, IJmuiden, and Milan, Turin, Genoa, Terni and Naples. They are listed in `overrides.yaml`.
- **Oil:** Western Europe had very little, so each country gets a fixed daily import from the scenario, plus small yields where they existed. Oil limits how fast a country can build armour; upkeep, which would cap how much armour it can keep, comes later.

Starting yields per game day:
- **Manpower:** 0.2 per province, plus 1 per million people in its city (Natural Earth's figures are modern metro populations). That gives Germany about 54 a day, the Netherlands 5 and France 41, before imports.
- **Steel:** 3 per steel province.
- **Imports:** every country gets 3 manpower and 2 steel, so even Luxembourg can build an infantry division every 10 days. Oil: Germany 5, Britain 8, France 6, Italy 4, the rest 1–2.

`scenario_1939.yaml` sets each country's starting stock. The default is 3 days of income, and at least enough for two infantry divisions. Germany's stock is set higher on purpose, at 200 manpower, 100 steel and 70 oil, so it can afford two armour divisions on the first day.

Factory provinces, where divisions are built, are those with a city of at least 400,000 people, plus every capital, adjusted in `overrides.yaml`. Occupied provinces yield half. Costs: infantry costs 30 manpower and 15 steel and takes 3 days; armour costs 15 manpower, 45 steel and 30 oil and takes 6 days.

**Consequences:**
- Natural Earth has no resource data, so the steel and oil regions are hand-picked approximations. They are written down in `overrides.yaml` so they are easy to tune.
- Conquest pays off: taking the Ruhr or Silesia shifts steel to the attacker.
- Balance pass (M5, #110): costs were tripled so armies stay in the tens. At the old costs Germany's 21 steel a day bought 4 divisions a day, and a 1939 game reached 500 German divisions. With the AI playing, a scripted German attacker beats Poland in about 4 weeks, France (through the Low Countries) 2 months later, and Britain over Kent a month after that. Steel is the limit that matters; manpower and oil pile up, which is left for a later pass with upkeep.
- Imports for every country (M6, #122): the Netherlands went from no steel to 5 a day (IJmuiden and the import), about one infantry division every 4 days. The same scripted German attacker beats Poland on day 28, France on day 98 and Britain on day 131.

## ADR-020: The player picks one country
**Decision:** a game starts with the player choosing one country. Only that country's units take the player's orders, and wars are declared through a command. Until the AI arrives (M5), other countries stand still and only defend where they are.

**Consequences:**
- The M4 gate is a one-sided war; an enemy that hits back is M5's job.
- Debug builds keep the debug panel, which works for any country, so tests and tablet checks can set up any situation.

## ADR-021: A defensive AI, the 1939 wars only, a daily autosave
**Decision:** the computer runs every country except the player's. It is part of the sim: deterministic, run every 6 game hours, and it gives orders only through commands. It defends: it holds its borders, counterattacks enemy divisions that come close when the odds are good, and builds divisions in its factories. It never declares war, so the only wars are those in `scenario_1939.yaml` and those the player declares. The game saves itself every game midnight and when the app goes to the background, to one autosave file; the start screen offers **Continue**. The player wins when every country at war with them has capitulated, and loses when their own country does.

**Consequences:**
- Enemies hit back but never start a new front, so the player controls how big the war gets. Wars along historical lines (Italy in 1940 and so on) can come later as scenario events.
- An army can't slip past a defended province without a fight (#106), without a zone-of-control rule the player has to learn.
- Counterattacks stay on the country's own soil: the AI attacks enemies standing in or holding its provinces at strong odds and pulls back when they turn poor (ADR-034). It never invades, but may take one weak spot (ADR-050).
- Without upkeep (since then ADR-048 adds it, and a second cap), the AI caps its army: it builds up to 1.5 divisions per front province, or half the enemy divisions on and next to its front if that is more, plus one for the capital. A country with a long front grows (Poland from 6 to about 22), France keeps pace when Germany masses on its short border, and Britain builds up only once Germans stand across the Channel.
- One autosave and no slots keeps the UI small; a pause menu with Save and Load can come later.
- Victory has no objectives or score yet; objectives per country are an idea for later (#111).

## ADR-022: Armies, fronts and attack plans; terrain matters
**Decision:** the player commands armies, not only single divisions, and terrain decides where an attack pays off.
- **Army:** a named group of one country's divisions. A division is in at most one army.
- **Front:** an army plus a neighbouring country. The army spreads over its country's provinces along that border and shifts as the border moves. It ends when that country capitulates or the border is gone. An order by hand takes a division out of the front until the player puts it back.
- **Plan:** an ordered list of target provinces for one army. Once started, the army attacks them one after another in that order (ADR-031); the player can stop and change it at any time. It attacks at good odds and breaks off at poor ones (ADR-034), and pauses with a message when it is too weak or can't reach the next target.
- **Terrain:** each province is plains, forest, hills, mountains or city. Terrain multiplies an attacker's attack and a division's marching speed, per unit type, with the numbers in data. The province being entered sets the speed for the whole leg.

Values (`data/units.yaml`, cities tuned in ADR-025), as the share of attack and speed that is left; plains change nothing:

| Terrain | Infantry attack | Infantry speed | Armour attack | Armour speed |
| --- | --- | --- | --- | --- |
| Forest | 80% | 80% | 50% | 50% |
| Hills | 75% | 75% | 60% | 60% |
| Mountains | 40% | 50% | 25% | 35% |
| City | 40% | 100% | 30% | 80% |

Armies, fronts and plans live in GameState, and are saved. The player changes them only through commands, so the AI can use them later; the tick itself moves fronts along and drops destroyed divisions.

**Consequences:**
- The play moves from repeating single orders to preparing a campaign, which is what Lars enjoyed at the M5 gate (PLAN §7). Single orders keep working.
- Natural Earth has no terrain per province, so part of it is hand-picked in `overrides.yaml`, like the steel regions (ADR-019).
- The AI still only defends (ADR-021). Its own offensives come in M7, so until then the player sets the pace of the war.
- Charging straight at the capitals costs more: the scripted German attacker, which ignores terrain, needs 188 days for Poland, France and Britain instead of 131 (#124).
- A bigger map, sea and air move from M6 to M8: more provinces with the same rules would not make the game more interesting.

## ADR-023: Terrain is drawn as symbols placed at build time
*Replaced by ADR-049: hills, woods and towns are part of the paper.*

**Decision:** `tools/terrain_art.py`, run by `make map`, draws a small atlas of trees, hills, mountains, houses and fields and picks a place for every symbol. The game turns the list into one mesh above the map and below the names and counters. The drawings are our own, made by that script; no outside art is used.

**Consequences:**
- A symbol stands wholly inside its province, clear of the edge, so it never crosses a border line and the map shader stays as it was.
- Symbols carry their own colours, partly see-through, and leave most of a province bare, so the country colour stays what you see first.
- They fade out by their size on the screen: plains and trees first, mountains last. Far out the map is only country colours.
- Changing a province's terrain means running `make map` again; terrain can't change during a game.

## ADR-024: Odds from the combat rules, and orders in a battle
**Decision:** the odds of an attack come from running the combat rule of ADR-018 forward with average luck (`Odds`), each division joining when it arrives and those too late left out, not from comparing strengths. An attack has good odds when it is won with at least 60% of its strength left, poor odds when it is lost and the defenders keep more than 30%, and even odds in between.
- The odds show without an extra tap: on the map next to the selected divisions and on a plan's targets, and with the reasons in a panel while an attack is on its way. A tap still gives the order at once.
- **Retreat** takes all your divisions out of a battle. Attackers walk back to where they came from. Defenders leave the fight at once and count as in the neighbouring own province they walk to; without one they can't retreat.
- **Reinforce** sends the idle divisions outside armies with the shortest march, until the odds are good, at least one and at most three at a time.
- A battle keeps what each country lost in it, for the message at its end. It is saved (save version 13).

**Consequences:**
- A change to the combat rules changes the odds with it. Against simulated battles, staggered arrivals and mixed types included, the forecast is at most 17% off in duration and 10 points in strength left; good and poor odds always named the winner.
- The odds don't know what the enemy will do: reinforcements it sends change them on the way.
- Known limit: the odds use the strength of now. A weakened defender that recovers while the attack marches is stronger than they say.
- `GameState.together` sends the events of several orders out as one list, so ordering a large group refreshes the odds once.
- The AI and plans decide by these odds too (ADR-034).

## ADR-025: Planning beats brute force
**Decision:** the balance pass of M6 (#130) compares a planned attack with sending every division straight at the capital, as the Netherlands against Belgium (`make balance`). A plan has to win with clearly fewer losses, and a bigger army must not be slower. Three changes do that:
- **A plan attacks with everyone at hand.** It used to send only what good odds ask for, often the divisions furthest away, while the rest waited at the old border and Belgium built up. Now all divisions next to the target go, timed so that the first ones that are enough together arrive together, and the others follow. Divisions elsewhere still come only when they are needed. As many as there are empty taken provinces stay behind, and a front puts twice the weight on taken ground, because that is where the enemy counterattacks (ADR-021). A plan waits only for divisions on their way to the attack, not for those moving along the front.
- **A planned attack is 50% stronger.** The bonus (`GameState.PLAN_BONUS`) holds only for divisions a running plan sends to its target, until that march or battle is over. An order by hand never gets it, whatever plan is drawn or started afterwards; each division remembers which it was (save version 14). The odds count it and the battle panel shows it. Without it, a plan and a charge through the same provinces cost about the same.
- **Cities are harder to attack:** infantry keeps 40% of its attack (was 60%), armour 30% (was 40%). A small army that charges at Brussels now risks losing the war.

| Divisions | Planned before | Planned after | Charge before | Charge after |
| --- | --- | --- | --- | --- |
| 5 | 39.8 days, 6.9 lost, 2 of 5 won | 7.3 days, 1.4 lost | 6.6 days, 2.1 lost | 11.9 days, 4.3 lost, 4 of 5 won |
| 7 | 15.2 days, 3.5 lost | 6.6 days, 1.4 lost | 6.0 days, 1.3 lost | 6.4 days, 1.7 lost |
| 9 | 11.9 days, 1.9 lost | 6.2 days, 1.1 lost | 5.8 days, 1.0 lost | 6.1 days, 1.4 lost |
| 12 | 13.1 days, 2.6 lost | 6.0 days, 0.8 lost | 5.5 days, 0.7 lost | 5.8 days, 1.0 lost |

Averages of 5 seeds; "lost" is the strength lost in battle, in full divisions. The charge starts spread along the border, like the plan. With a plan drawn but never started, the charge does exactly the same. Straight from the factories it does worse: 1.5 to 2.9 lost and 6.4 to 8.1 days. Eight other seeds (101 to 108) give the plan the same results within 0.1, and the charge 4.9 lost and 3 of 8 won with 5 divisions, and 7.6 days and 2.0 lost with 7.

**Consequences:**
- The gain is in losses, not in days: marching takes most of the time, and a charge through Antwerp marches the same way. A charge by 7 or more divisions is at most 0.2 days faster than a plan.
- Germany charging at Poland wins on day 24 instead of 16, closer to 1939.
- Since ADR-030 battles are fought at the border, which changes these numbers; the ones of now are there.
- Income stays as it is. The Netherlands has 5 divisions after about a week, 7 after two and 12 after about 33 days; manpower is the limit there, not steel.
- One army works on one target at a time (ADR-031), which is slow against a large country. Against Poland a plan is slower than a charge and loses more.

## ADR-026: Marches stop at ground that closes
**Decision:** whenever a province changes hands, which is also when a capitulation ends wars, every division's march is checked against where it may go: ground its country controls or is at war with.
- A march stops at the last province before the closed ground. A division already on the leg into it turns round and walks back the way it came, like an attack that breaks off. Its goal is dropped; it isn't re-planned.
- A division left standing on closed ground walks home at once, towards the nearest province its country controls and no further than the first one on the way. Only this walk may cross neutral ground, and it goes around enemies when it can. It takes no neutral ground it crosses. The player can redirect it to any province it can reach over open ground, but can't stop it on closed ground.
- **Ground the enemy takes (#195)** stops a division that its front sent to hold a province there or behind it, in the same way, so that they don't attack alone, one after another. But they go on to take it back when nobody is there, or when the country's divisions on their way and those already fighting there have good odds together (ADR-034). Every front run (6 hours) weighs that again for those still marching. The save remembers which divisions go on (`retaking`; older saves load without it). Attacks by a plan and orders by hand always go on, also those of divisions in an army without a front. The same holds when an ally's ground becomes the enemy's because it capitulates or war is declared on it. The computer's divisions march on as before (#208).

**Consequences:**
- The rule is in `GameState` and holds for orders by hand, fronts, plans and the AI alike. A division that stopped is idle again, so its front or the AI gives it a new task within 6 hours.
- No division gets stuck on neutral ground, except one with no way home at all, such as when its country controls nothing; it stands still until it has one or its orders open up. One that is ringed in and has to walk through enemy ground takes the first enemy province on its way and stays there.
- Turning back in the middle of a leg is an exception to ADR-017, which finishes the leg first: that would end on neutral ground.
- The save holds nothing extra: the walk home is an ordinary route. Divisions stranded in an older save set off at the next change of hands.

## ADR-027: A plan attacks several targets at once
**Superseded by ADR-031.**

**Decision:** divisions the first target of a plan doesn't need attack the next targets beside them, wherever they are strong enough (1.5 to 1). Only the first target calls in divisions from elsewhere, if the whole army is enough for it, and makes do with even odds. Divisions no target needs join the first attack next to them. While a plan runs, the front only fills provinces that have no division, so that most stand ready for the next target; the last division in a threatened province stays there. The plan pauses only when it can do nothing at any target.

Averages of 5 seeds (`make balance`); "lost" is the strength lost in battle, in full divisions:

| Attack | One target at a time | Several at once | Charge |
| --- | --- | --- | --- |
| Belgium, 5 divisions | 7.3 days, 1.4 lost | 5.7 days, 1.4 lost | 11.9 days, 4.3 lost, 4 of 5 won |
| Belgium, 7 divisions | 6.6 days, 1.4 lost | 5.3 days, 1.4 lost | 6.4 days, 1.7 lost |
| Belgium, 9 divisions | 6.2 days, 1.1 lost | 4.9 days, 1.3 lost | 6.1 days, 1.4 lost |
| Belgium, 12 divisions | 6.0 days, 0.8 lost | 4.7 days, 0.9 lost | 5.8 days, 1.0 lost |
| Belgium over Liège, 7 divisions | 14.6 days, 3.3 lost | 5.5 days, 1.5 lost | as above |
| Belgium over Liège, 9 divisions | 19.9 days, 5.7 lost | 5.4 days, 1.4 lost | as above |
| Poland, one German army | not won in 180 days | 25.0 days, 4.6 lost | 23.5 days, 10.4 lost |

The rows over Liège with one target at a time, and that for Poland, are averages of 4 seeds.

**Consequences:**
- A plan is now faster than a charge at Belgium, and against Poland it loses half as much but takes longer: 1.5 days on these seeds and 4.5 on seeds 101 to 108 (25.0 days and 4.9 lost, against 20.5 and 9.5). With 9 or more divisions a plan against Belgium loses 0.1 to 0.2 more than before, for more than a day gained.
- The length of a plan matters: before the last division in a province stayed put, on 8 seeds Poland took 31 days with 8 targets kept in the plan, 22 to 26 with 12 to 20, and 17 with 30.
- A small army does badly over Liège: 5 divisions win only 5 of 13 wars, as they are too weak for Brussels after the hills. Over Antwerp they win all 13. With one target at a time they won 6 of 13 over Liège, but a failed attempt only stalled; now it often costs the whole army. Which way to go stays the player's choice.
- Letting later targets call in divisions from elsewhere too was tried and dropped: with 20 targets Poland took 39 days, as the army marched back and forth.

## ADR-028: An army can hold a stretch of the border
**Decision:** a front (ADR-022) covers the whole border with a country, or a stretch of it: the own provinces the player taps. An army spreads, fills gaps and weighs threats only within its stretch; divisions of other armies that stand there count too, as they do on a whole border. Its plan may still attack any target it can reach.
- **Moving along:** ground taken from the enemy joins one stretch: the one it was in before, else that of the army whose division took it, else of the lowest-numbered army with a stretch next to it. Provinces of a stretch that are lost or behind the line don't count, but come back when the border does.
- **Falling back:** when a stretch loses a province, the own provinces behind it that come on the border join it.
- **Gone:** when nothing of a stretch is on the border, the army covers the whole border again and a message says so.
- **Changing it** stops divisions that march over own ground at the next province, so that they are placed anew while the player is still tapping.

**Consequences:**
- Without a stretch nothing changes: `make balance` gives the same numbers, and the AI doesn't use it.
- The save version stays 14. An army in a save without a stretch covers the whole border, so games from the M6 preview go on.
- Stretches may overlap. The map then shows the selected army's colour, else the newest army's; an army on the whole border shows only where no stretch is.

## ADR-029: Realism first, then time and fun
**Decision:** a mechanic starts from how it worked in 1939–1945: who had it, what it was for, how far and how fast it went, and what stopped it. It changes only where game time (one tick is one hour, neighbouring province centres are about 100 km apart) or fun requires it, and by as little as possible. The ADR of the mechanic says what differs and why.

**Consequences:**
- Between two realistic options, the one that gives the player a clearer decision wins.
- A rule holds for the player and the AI alike.
- New units and mechanics (#161) are judged by this rule before they are built.

## ADR-030: Battles are fought at the border
**Decision:** an attacker stops at the border and fights there, instead of at the far end of its leg, on top of the defenders' city. The defenders stay in their province.
- After a win the attackers march the rest of the leg, and take the province when they arrive. New defenders stop them where they are, and the fight goes on there.
- An attacker that breaks off walks back only what it walked.
- The border is a share of each leg, computed by `tools/build_map.py` (`borders` in `provinces.json`, in the order of `neighbours`): where the straight line between the two cities leaves the one province and enters the other, halfway over water or over a third province in between. It is kept between 10% and 90% of the leg, so that both sides stand clear of the cities. Halfway along every leg would need no data, but on a third of the legs the border is outside 35–65%, and the fight would show inside one of the provinces.
- Odds, plans and reinforcements count an attacker as there when it reaches the border.
- An army that pulls out of a battle by itself says so.

Averages of `make balance`, 5 seeds for the Netherlands against Belgium and 10 (101 to 110) for Germany against Poland, with the plans of ADR-027; "lost" is in full divisions. ADR-031 has the numbers since:

| Attack | Before | After |
| --- | --- | --- |
| 5 divisions, planned | 5.7 days, 1.4 lost | 5.8 days, 1.3 lost |
| 5 divisions, planned over Liège | 21.2 days, 5.0 lost, 3 of 5 won | 12.7 days, 2.8 lost |
| 5 divisions, charge | 11.9 days, 4.3 lost, 4 of 5 won | 11.7 days, 4.5 lost, 4 of 5 won |
| 7 divisions, planned | 5.3 days, 1.4 lost | 5.2 days, 1.4 lost |
| 7 divisions, charge | 6.4 days, 1.7 lost | 6.4 days, 1.6 lost |
| 12 divisions, planned | 4.7 days, 0.9 lost | 4.5 days, 0.7 lost |
| 12 divisions, charge | 5.8 days, 1.0 lost | 5.6 days, 0.8 lost |
| Germany–Poland, planned | 25.0 days, 4.8 lost | 22.9 days, 6.8 lost |
| Germany–Poland, charge | 21.4 days, 9.9 lost | 37.4 days, 15.5 lost |

**Consequences:**
- Taking a province takes longer, often a day after the battle, and the enemy can use that day. This fits 1939–1945 (ADR-029): a beaten enemy gave way first, and occupying the ground took marching.
- Germany charging at Poland without a plan needs 16 days more. Its losses per day stay the same (0.4 divisions); the war lasts longer, because Poland takes back more ground (17 provinces a game instead of 11). A plan is 2 days faster and loses more. Battles that start again before the winner has arrived explain 0.3 of the 2.0 extra divisions lost by plan and 1.1 of the 5.6 by charge.
- The save keeps version 14. Attackers in an older save stand at the far end of their leg; their battle goes on there, and they enter as soon as they win.
- A defender that is on the road when it retreats walks back over that road first (`back_over`), also when it has to retreat again on the way; before, it jumped to its city. It walks each part of that road at the speed of the province that part leads into (ADR-022).
- At the border a counter is drawn a little back on its own side, so that two divisions attacking each other both show. The shift grows and fades along the march, so nothing jumps.
- Zoomed out, the counters are larger than the distance to the border. Attackers are then drawn further back, so that they don't cover the defenders, and can shift a little when a battle starts or is won.

## ADR-031: A plan runs step by step
**Decision:** an army attacks only the first target of its plan that isn't taken yet, however easy a later one is. This replaces ADR-027, in which divisions went straight to later targets beside them: with the plan Liège, Brussels, Antwerp, they fell in the opposite order. Lars expects the order he drew.
- **The attack:** every division next to the target joins it, and others are called in when it needs them (ADR-025).
- **The rest holds the line:** it spreads over the front or the army's stretch by threat, as without a plan.
- **A target that is lost again** returns to its place in the drawn order, so it comes before the later ones. Attacks already under way go on. The army forgets what it took when the plan is done or cleared, or the front ends.
- **Too weak or out of reach:** the plan pauses with a message and never skips ahead.
- **Attacking in several places** takes several armies, each with its own stretch (ADR-028) and plan.

ADR-034 has newer numbers. Averages (`make balance`), as days and strength lost in divisions; seeds 1 to 5, for Poland 11 to 20. The ADR-027 column is from before battles at the border (ADR-030), the other two from after:

| Attack | ADR-027 | Step by step | Charge |
| --- | --- | --- | --- |
| Belgium, 5 divisions | 5.7 days, 1.4 lost | 7.6 days, 1.4 lost | 11.7 days, 4.5 lost, 4 of 5 won |
| Belgium, 7 divisions | 5.3 days, 1.4 lost | 6.5 days, 1.2 lost | 6.4 days, 1.6 lost |
| Belgium, 9 divisions | 4.9 days, 1.3 lost | 6.2 days, 0.9 lost | 6.0 days, 1.2 lost |
| Belgium, 12 divisions | 4.7 days, 0.9 lost | 6.0 days, 0.7 lost | 5.6 days, 0.8 lost |
| Belgium over Liège, 5 divisions | 21.2 days, 5.0 lost, 3 of 5 won | not won in 60 days, 1.4 lost | as above |
| Belgium over Liège, 7 divisions | 5.5 days, 1.5 lost | 19.1 days, 3.3 lost | as above |
| Belgium over Liège, 9 divisions | 5.4 days, 1.4 lost | 12.3 days, 3.1 lost | as above |
| Belgium over Liège, 12 divisions | 5.3 days, 1.3 lost | 11.7 days, 1.0 lost | as above |
| Poland, one army | 24.8 days, 5.4 lost | 73.9 days, 19.6 lost | 36.5 days, 15.0 lost |
| Poland, four armies | 31.2 days, 5.7 lost | 38.1 days, 10.7 lost | as above |

The scripted player draws the Polish plans a bit differently now than for the ADR-027 numbers.

**Consequences:**
- Against Poland a plan with four armies is about as fast as a charge and loses less; with one army it takes twice as long and loses more. Poland gives up only after losing Warsaw and half of its 34 provinces, and one army takes them one by one.
- "Not won in 180 days" in ADR-027 had another cause: Poland took back a target on the way to Warsaw, which stopped the plan for good. Lost targets now return.
- Over Liège, the first divisions attack Brussels while the others are still in the hills, and Belgium reinforces. A small army pays for that: 7 divisions need longer than 9, and 5 get stuck. Over Antwerp 5 win.
- Letting the rest only fill empty provinces, or move up behind the target, was tried and dropped, before ADR-030. Over Liège 9 divisions then took 13 days, but with three or four armies Poland took longer, and with three it was not always won.
- Targets that share a number and are attacked together would help: in a prototype, one army took Poland in 54 days with 3 targets per step and 43 with 6. That needs a new control, so it waits until several armies turn out not to be enough.

## ADR-032: Soft and armoured targets
**Decision:** every unit type is a soft or an armoured target, and has one attack number against each. Damage is still spread evenly over the other side (ADR-018); each division takes it at the number for its own kind. The numbers are in `data/units.yaml` and the table of ADR-018, so a new type needs no new combat code. This is how it was in 1939 (ADR-029): a rifle did little to a tank, and an anti-tank gun little to infantry.

On plains, with average luck, against a dug-in division:

| Attack | Before | After |
| --- | --- | --- |
| Armour on infantry | wins, 39% left | wins, 60% left |
| 2 infantry on armour | wins, 71% left | wins, 60% left |
| Armour on armour | loses in 16 hours | loses in 21 hours |
| Infantry on infantry | loses in 41 hours | the same |

**Ratings look at the other side.** Whether to attack is up to the odds (ADR-034). To choose which divisions go first, the AI and plans rate them (`GameState.attack_power`). Counting only the damage an attacker does would send tanks into anti-tank guns, so its worth is the mean of two things: the damage it does to these defenders, and how long it lasts against their fire:

worth = √(attack against them × terrain × own defence × their defence ÷ their attack against its kind) × strength

- For infantry against infantry on plains this is the attack number, 4. Terrain weakens only the damage done, so it is under the root.
- **Mixed defenders:** the attack is the average over their divisions, as damage is spread evenly. Their defence and fire are added up by strength.
- **Unknown or no defenders** count as infantry, by far the most common type.
- **Threat** along a front uses the enemy's attack against the mix of divisions that hold it: the army's, or for the AI all of the country's.
- **A stack on the map** shows the type with the most attack against those it fights, and outside a battle against infantry.
- The odds need no rating: they run the combat rule itself (ADR-024).

`make balance`, before and after, as in ADR-031, measured while plans still went by a ratio of these ratings (ADR-034 has newer numbers): Poland and every attack on Belgium over Antwerp or by charge give the same numbers, as no armour fights there. Over Liège:

| Divisions | Before | After |
| --- | --- | --- |
| 5 | not won in 60 days, 1.4 lost | not won in 60 days, 0.4 lost |
| 7 | 19.1 days, 3.3 lost | 19.2 days, 3.6 lost |
| 9 | 12.3 days, 3.1 lost | the same |
| 12 | 11.7 days, 1.0 lost | the same |

To see armour at work, the same with every Dutch division beyond the first two as armour, for 5 / 7 / 9 divisions:

| Attack on Belgium | Before | After |
| --- | --- | --- |
| Over Antwerp, planned | 1.3 / 1.2 / 1.0 lost, 5.5 / 4.8 / 4.6 days | 1.1 / 0.8 / 0.8 lost, 5.5 / 4.9 / 4.5 days |
| Charge | 2.0 / 1.6 / 1.1 lost, 5.5 / 4.7 / 4.2 days | 1.5 / 1.2 / 0.7 lost, 5.3 / 4.6 / 4.0 days |
| Over Liège, planned | 8.6 / 2.5 / 2.4 lost, 46.9 (2 of 5 won) / 16.7 / 12.2 days | 0.9 / 2.0 / 1.2 lost, 51.9 (1 of 5 won) / 27.6 / 16.1 days |

**Consequences:**
- Over Antwerp and by charge, armour loses less. With 7 of 9 divisions armour, a charge now loses as little as a plan.
- The odds always named the winner for infantry and armour, at most 19% off in duration (armour on armour) and 8 points in strength left, over 40 battles each. With anti-tank guns, battles that hang in the balance can go the other way: 2 armour against infantry and anti-tank has poor odds, and won 2 of 40 simulated battles.
- Saves keep version 14: they hold the type of a division, not its numbers.

## ADR-033: Anti-tank guns and motorised infantry
**Decision:** two more unit types, as data only (`data/units.yaml`), with the numbers of #164. Both are soft targets.

| Type | Speed | Attack per hour: soft / armoured | Defence | Cost: manpower / steel / oil | Build time |
| --- | --- | --- | --- | --- | --- |
| Motorised | 60 km/day | 4 / 3 | 4 | 30 / 20 / 10 | 4 days |
| Anti-tank | 40 km/day | 2 / 10 | 3 | 20 / 20 / 0 | 3 days |

- **Anti-tank guns defend.** They were dug in and waited for tanks, so when they attack 40% of their attack is left on every terrain, plains included, on top of what infantry loses there. Next to infantry, one stops two armour divisions; alone it falls to infantry.
- **Motorised infantry** gets off its trucks to fight, so it fights like infantry. Off the road it slows down like armour. A city has streets, so there it keeps its full speed.
- **The 1939 start** swaps ten infantry divisions one for one, so every country has as many as before. Germany: armour in Wrocław, motorised in Szczecin, anti-tank in Saarbrücken. France: armour in Meurthe-et-Moselle, motorised in Nord, anti-tank in Moselle. Britain: motorised in Hampshire. Anti-tank in Łódź, Liège and Gelderland.
- **Names** come from `units.yaml` too (`name`, and `use`: one line on what the type is for), as an ID like `anti_tank` can't be shown.
- **The province panel** gives the terrain effects only for types the player has. On plains the battle panel calls the loss "towed guns".

**Consequences:**
- The AI builds these types too, and sends anti-tank guns to where the armour is (ADR-038).
- With one anti-tank division among the Dutch, a small army that charges Belgium now loses, while the plan over Antwerp still wins.
- Saves keep version 14, as a new type is only a new value. A running game keeps its divisions and can build the new types.

## ADR-034: Plans and the AI go by the odds
**Decision:** plans and the AI decide by the combat forecast the player sees (`Odds`, ADR-024). Comparing a rating with a ratio was a second opinion: it counted terrain in full, although terrain weakens only the damage done and not the damage taken, so a plan refused attacks on cities and mountains that the map called good, most of all with armour and anti-tank guns.

- **A plan attacks** at good odds (at least 60% left), never at even ones. It pulls back when the odds turn poor.
- **Calling in others:** until the odds are strong (at least 75% left), and only if everyone together makes them good. A plan starts at good odds without waiting for those who need long.
- **Waiting:** when less than 90% would be left, the plan waits for divisions that arrive within 48 hours. Everyone next to the target stays there meanwhile. An attack under way gets help as long as it will be won.
- **Saying why** (#176): the army remembers which divisions it waits for: those that arrive within 48 hours, else the first on the march that make the odds good, else its guns. When it is too weak for now, it is everyone still on the march. The panel says how many, and how long the last one takes. It is saved with the army; older saves load without it. An army whose own divisions have no way to the target stops with "can't reach", not "too weak", unless one of them is attacking: that may open the way.
- **48 hours stays** (#176): with 24 or 12 hours, seven divisions over Liège lose twice as much and one game of ten, and against Poland the total wait gets longer.
- **No way back** (#218): divisions on taken ground spread only over taken ground at the front. They go back to the own border only when none of the army's front is taken. New divisions and those still at home hold the own border, which can stay empty meanwhile. The computer never invades (ADR-021), but it does take its own ground back. Before, a plan that was too weak sent divisions home from Liège and then attacked Brussels without them. Seven divisions now take 24 days instead of 29 and lose 1.5 instead of 2.6, five stay at 25 days; Poland takes one army 71 days instead of 81 (10 seeds each).
- **Armies together:** a plan counts the divisions of the country's other armies whose running plan is at the same target now (#191). Each army orders only its own and keeps to its own order of targets. An army that is too weak alone waits for the next run, at most 6 hours, when the other hasn't started, so there is time to start both. Then it stops, once none of the divisions it counts is on the march any more. Only divisions that can march there count, in the plan and in the odds on the map.
- **The AI** counterattacks at strong odds, with as few divisions as that takes, and pulls back at poor ones.
- `GameState.attack_power` only orders divisions by how well they suit the enemy (ADR-032).

`make balance`, as days and strength lost in divisions, with unseen seeds (101 and up) in brackets. Belgium over Antwerp and by charge stay the same. Over Liège:

| Divisions | Before | After |
| --- | --- | --- |
| 5 | not won in 60 days | 27.4 days, 3.9 lost (27.4, 4.0) |
| 6 | 20.5 days, 1.3 lost | 19.3 days, 2.6 lost (19.5, 2.8) |
| 7 | 32.1 days, 1.9 lost | 20.9 days, 1.6 lost (21.0, 1.7) |
| 8 | 15.0 days, 3.6 lost | 14.9 days, 3.5 lost (15.2, 3.7) |
| 9 | 18.9 days, 1.1 lost | 17.4 days, 2.0 lost (17.6, 2.1) |
| 12 | 16.9 days, 1.5 lost | 14.8 days, 1.7 lost (14.8, 1.7) |
| 6, 4 of them armour | not won in 60 days | 16.7 days, 3.0 lost (16.3, 2.6) |
| 7, 5 of them armour | 14.3 days, 3.1 lost | 11.8 days, 2.3 lost (12.4, 2.4) |
| 9, 7 of them armour | 16.4 days, 1.8 lost | 12.6 days, 2.4 lost (12.7, 2.4) |

Poland, with the old plans against the new AI in the middle:

| Attack | Before | Old plans, new AI | After |
| --- | --- | --- | --- |
| One army | 63.6 days, 11.7 lost | 76.1 days, 17.4 lost | 70.6 days, 16.7 lost (70.2, 14.7) |
| Four armies | 28.4 days, 6.0 lost | 30.2 days, 6.9 lost | 29.9 days, 7.5 lost (29.9, 7.5) |
| Charge | 50.5 days, 26.2 lost, 9 of 10 won | 42.2 days, 18.8 lost | 42.2 days, 18.8 lost (41.9, 18.2) |

Ten other seeds (201 to 210) are harder on one army: 60.6 days and 9.4 lost before, 79.9 and 18.1 with the old plans against the new AI, 77.1 and 18.0 after. Four armies: 27.2 days and 5.5 lost, 30.0 and 7.0, 30.1 and 7.4.

**Consequences:**
- **Why attack at good odds instead of waiting for more:** over Liège, 7 divisions that waited a day for a fifth met two new Belgian divisions in Brussels. The odds can't foresee those (ADR-024). Waiting pays only when help is near.
- The Polish AI counterattacks better. That makes planned attacks on Poland cost more, most of all with one army; the new plans do about as well as the old ones there.
- Small armies win where they got stuck, but lose more doing so.
- A run of all armies takes about 9 ms instead of 7.5 on the server, once every 6 hours of game time. The forecast follows divisions of the same type, strength and arrival as one, so 100 divisions against 50 take about as long as a normal run (#192). When all their strengths differ, as after battles, they still take about 80 ms on the first run, and about 160 ms when two armies share the target (#204).

## ADR-035: Artillery shells the next province
**Decision:** artillery is a unit type that shells an enemy province next to its own and never marches in (#165, #161).

| Type | Speed | Target | Attack per hour: soft / armoured | Defence | Cost: manpower / steel / oil | Build time |
| --- | --- | --- | --- | --- | --- | --- |
| Artillery | 30 km/day | soft | 4 / 1 | 2 | 15 / 30 / 0 | 4 days |

It keeps 80% of its attack into hills, 70% into forest, 60% into cities and 30% into mountains.

- **The order** is the one to attack. Guns next to the target shell it from where they stand; others first march, over own ground, to the nearest own province next to it. A group with infantry does both. Guns without an enemy to shell stay where they are.
- **Stored** as one field of the unit, `shelling`: the target province, or 0. It ends with any new order or a retreat, when no enemy is left in the target, with peace, and when the guns end up somewhere they can't reach it from. Guns that are attacked themselves defend their province and shell on if they survive.
- **Shelling alone** does the damage of an attack (ADR-018), with one random draw per gun an hour, but takes no division below 70% strength. Shelled divisions don't recover. Guns that aren't shelled do.
- **Return fire:** artillery in a shelled province that has no target of its own fires back at the guns, and only at them, by the same rules.
- **In an attack** on the target the guns add their attack to that of the attackers, with their luck and without the limit. The defenders can't reach them.
- **Never on enemy ground:** guns only march over ground their country controls (or an ally, ADR-037). When that changes they turn round or walk home, and they never go through enemy ground to get there.
- **Shelling is not a battle.** `in_battle`, `attacking` and `battle_at` stay false; `is_idle` is false too, so fronts and the AI leave the guns alone. Retreat pulls the attackers out and lets the guns go on. Reinforce sends guns to defend, not to attack.
- **The odds** count guns that shell the target, those on their way when they arrive, and selected ones that would.
- **The 1939 start** swaps one infantry division each for artillery: Germany in Karlsruhe, France in Bas-Rhin, the batteries that faced each other across the Rhine.

**Is it realistic?** (ADR-029) Field guns reached 11 to 17 km. Province centres are about 100 km apart, but both armies stand at the border (ADR-030). Across the Channel it is generous; there only the heavy guns at Calais and Dover reached the other side. The 70% limit is for fun: guns alone shouldn't empty a province.

With average luck: one gun brings one infantry division on plains down to 70% in about 9 hours, two in 19. Two infantry divisions and a gun beat two dug-in ones with 48% left; without the gun they lose. One infantry division that reaches a gun beats it and keeps 60%.

**Consequences:**
- Plans use the guns of their army. On a front, guns stand where another division does, also without a running plan (ADR-036).
- The AI builds guns and shells by itself (ADR-038).
- The odds use the strength of now, so they don't foresee what the guns do before the attackers arrive.
- Saves keep version 14; older ones load with guns that have no target. A game without artillery plays exactly as before.

## ADR-036: Attack plans use artillery
**Decision:** the guns of an army with a running plan shell the target of the current step (#180), by the same order as by hand (ADR-035).

- **Moving up:** guns go to the nearest province next to the target where another division of their country is, over own or allied ground, and shell from there before and during the attack. When a target falls they follow to the next one. They never march in.
- **Never alone:** on a front a gun doesn't count as holding a province, so the last other division isn't sent away because guns are there. Guns spread only over provinces that another division holds, and stay where they are while a plan runs: a gun sent along the front when a target was empty but not taken yet had to come back and reached the next battle a week late. One that is left alone goes back to the nearest division, also when it was shelling or the plan has stopped. Guns ordered by hand stay where they are.
- **Who is company:** a division that holds ground (no scouts, ADR-041) and is there, or will be within 12 hours. A gun also sets out for a province that a division reaches before it, and waits where it is for one that comes before it could walk to another: on the road it is as alone as there (#212). Guns go to where the divisions are; no division stays behind for them.
- **Alone next to the target:** a gun stays when the attack can start now, or once the guns have shelled. When the plan waits for more divisions, it goes to its company, also when it shells the target already.
- **The odds** of a plan count the guns, for the player and for the plan alike: those that shell the target now, and those that can be there within a week. Guns the player orders by hand shell where they are told, and count when that is the target.
- **Waiting:** a plan attacks at good odds without waiting for guns more than 48 hours away. When the odds aren't good yet, it waits only if they will be once the guns have shelled every defender down to 70%, the limit of shelling, with the allies that attack already. It never waits for a gun more than a week away (about 200 km): neither the plan nor the map counts it. If all that isn't enough, it stops as too weak: guns that shell already go on, others are not sent.
- **Breaking off:** guns take no losses, so with them the forecast can promise a win until every division is worn out. When the odds of a battle under way are no longer good, and would be poor without the guns, the army pulls back, and the message says "too weak without its guns". An army whose plan was stopped and the AI (ADR-038) follow the same rule. The same goes for guns of an ally, and allied divisions that fight along count in both.

Before and after, as days and strength lost in divisions, 10 games each on seeds not used before (1101 to 1110), with the AI of ADR-038. Every third Dutch division and every fourth new German one is artillery, with half guns every second. "Other order" starts the count elsewhere. An army without guns plays exactly as before.

| Attack | Before | After | Infantry in place of the guns |
| --- | --- | --- | --- |
| Liège, 5 divisions, 2 guns | never won in 60 days | 22.9 days, 3.1 lost | 25.7 days, 3.5 lost |
| Liège, 5, other order | never won | 23.9 days, 3.4 lost | 25.7 days, 3.5 lost |
| Liège, 5, half guns | never won | 27.1 days, 1.6 lost | 25.7 days, 3.5 lost |
| Liège, 7 | 56.2 days, 8.4 lost, 2 won | 19.2 days, 2.3 lost | 30.0 days, 6.8 lost, 7 won |
| Liège, 7, other order | 25.9 days, 4.9 lost, 8 won | 20.9 days, 1.5 lost | 30.0 days, 6.8 lost, 7 won |
| Liège, 7, half guns | never won | 17.5 days, 2.5 lost | 30.0 days, 6.8 lost, 7 won |
| Liège, 12 | 13.8 days, 1.7 lost | 14.8 days, 2.1 lost | 13.4 days, 2.2 lost |
| Liège, 12, other order | 17.1 days, 4.5 lost | 15.0 days, 1.7 lost | 13.4 days, 2.2 lost |
| Liège, 12, half guns | 23.1 days, 5.2 lost | 18.9 days, 0.9 lost | 13.4 days, 2.2 lost |
| Poland, four armies | 37.9 days, 8.0 lost | 35.7 days, 6.5 lost | 35.3 days, 7.9 lost |
| Poland, four armies, other order | 34.4 days, 8.2 lost | 34.2 days, 7.9 lost | 35.3 days, 7.9 lost |
| Poland, one army | 72.9 days, 14.8 lost | 66.6 days, 12.6 lost | 67.4 days, 14.7 lost |
| Poland, one army, other order | 67.5 days, 14.3 lost | 67.6 days, 11.7 lost | 67.4 days, 14.7 lost |

**Consequences:**
- **Belgium:** armies of 5 and 7 with guns win where they got stuck, mostly sooner than with infantry instead. With 12 divisions infantry is up to 5 days faster.
- **Poland:** the guns are hardly used. With four armies they fired 0 to 123 hours in a whole game, as the front moves faster than they march (30 km a day). They bring no clear gain there. #169 is the balance pass.
- **Why no holders:** when guns counted as holding a province, the infantry marched off and left them alone next to the enemy. Help for the next attack was then up to 158 hours away.
- **Why break off:** Belgium brings new divisions into Brussels during the attack, which the odds can't foresee (ADR-024). Without guns the odds then turn poor and the army leaves unharmed; with them it won the battle and had nothing left for the next one.
- The map can show even odds for a battle that a plan breaks off.
- Guns get no bonus for a planned attack.
- A run of all armies takes about 1 ms longer on the server, once every 6 hours of game time.
- When the ally whose ground they stand on capitulates, guns without another division walk home (ADR-037).
- `make simulate` builds artillery too, and checks that a front leaves no guns alone on taken ground for more than 36 hours, or longer than the way to another division took at the start. Guns that shell the target of their running plan may be alone for 3 days. For the check only divisions that are there count.
- **The price of company:** the numbers above are from before the rule on who is company. Over Liège that makes no clear difference. With 9 orders of guns, armies of 5 and 7 divisions took about a day longer (22.0 to 23.2 and 19.1 to 20.2 days). In 55 pairs of games with other orders they were as fast or slightly faster (23.0 to 22.7 and 18.9 to 18.4 days, for example). Single orders differ by up to 4 days, so the day looks like chance. All of these games were won, but with 3 guns of 5 divisions few are: 1 of 10 before, 3 of 10 now. When Brussels falls, the guns in Liège walk three days to the infantry there instead of shelling Antwerp alone. Against Poland guns were alone next to the enemy for 209 hours in 16 games instead of 782, at most 39 hours instead of 259.
- The start decides more than the seed: a fair comparison needs several orders of guns.

## ADR-037: Allied ground, and battles of several countries
**Decision:** divisions may cross the provinces of allies (#187, option 1 by Lars), and several countries can fight on each side of a battle (#97). Britain can now reach Germany over France, as in 1939.

**Allies** are two countries at war with the same enemy and not with each other. Nothing is signed: it follows from the wars, so it isn't saved. `GameState.allied` decides, and `friendly` (own or allied ground) is what marches, routes, retreats, recovery, shelling and fronts ask.

**Ground**
- Crossing or standing on allied ground changes nothing there: no owner, no controller, no income, no building.
- **Freeing it:** a province the enemy took from an ally goes back to that ally, whoever drives the enemy out.
- **Enemy ground** goes to the country whose division enters first; in the same hour, to the division with the lowest number. The others go on over it as allied ground.
- **The shared war ends:** the ground closes and the divisions walk home (ADR-026).
- **The ally capitulates:** its provinces go to the enemy, but divisions of allies that stand in one hold it for their own country, as if they had marched in. They don't vanish or stand on ground the enemy gets for free. Artillery alone takes no ground, so it walks home.
- **War on an ally** can't be declared while divisions of one stand on the other's ground: an army could otherwise appear behind the front. A message says to move them out first. Those still on their way by hand keep their order and attack, those on their way to a front follow ADR-026, and artillery turns round: it never enters enemy ground (ADR-035).
- Divisions recover on allied ground as on their own. France supplied the British army there too.

**Fronts and plans:** the stretch of ADR-028 may hold allied provinces next to the enemy. The player taps Alsace instead of Germany.
- Without a stretch a front is still only the own border. An army never spreads over an ally's border by itself, so it doesn't take over the defence of France, and it holds only what the player tapped.
- It counts only its own country's divisions there. The French stay where they are, so the province holds both.
- The player can only tap a province for a stretch if a division of the army can get there: Britain can't tap Poland. When a province is cut off later, the divisions of a country with allies spread over the ones they can reach. For a country without allies only those in the rear do (#232); those at the front stay where they are: a needy East Prussia then keeps the German border from moving about, which costs fewer divisions. For a computer that defends they all stay.
- A plan attacks from friendly ground that the country across the front doesn't hold: with a front against an ally, its own provinces are no base. A target an ally took counts as taken.
- Ground the army takes or frees joins its stretch. When France loses a province of the stretch, the French provinces behind it join, as in ADR-028. With nothing left the army goes to its own border, or the front ends.

**Battles**
- There is one battle per province. Its attackers are all divisions at the border with an enemy inside, its defenders all divisions inside with an enemy among the attackers.
- Each country hits only its enemies, its damage spread evenly over them. With one country on each side, or allies against one enemy, this is the rule of ADR-018, with the same random draws.
- Artillery supports an attack unless it is at war with all attackers.
- Losses are kept per country. The panel names every country, the message at the end what you, the enemy and each ally lost.
- **Retreat** pulls out only your own divisions, onto own ground if there is any, else allied. The others fight on. **Reinforce** sends your own, over allied ground too.
- The odds count allies that attack already, for the player, plans and the AI, and the map shows what the plan goes by. They don't count allies still on their way. A country without an enemy left in the battle sits out, in the forecast as in the battle. Two of your armies at one target, one on allied ground and one on your own, count each other (#191).

**The AI** still only defends, on its own ground (ADR-021): its routes stay on what its country controls. It ignores allied divisions in its provinces when it places its own, so its defence never depends on them.

**On the map** allied counters stand side by side, also when they attack over the same leg. Smoke, swords and firing figures show only in battle.

**Which games change:** in 1939 France, Britain and Poland are allies, so a game as one of them has more ways to go. A game in which only the player's own country fights its enemies plays as before, and `make balance` gives the same numbers.

**Consequences:**
- Germany gets stronger where the British stand: the AI builds by the enemies next to its border.
- Wars alone make allies, so two countries that share an enemy by chance are allies too, such as the Netherlands and France once both fight Germany.
- Saves keep version 14.
- Not in this decision: landings, and allies that agree on plans with each other.

## ADR-038: The AI builds and uses every unit type
**Decision:** the computer's countries answer what they see at their front (#166). They still only defend, on their own ground (ADR-021).

**What it builds**, once a day, up to the army size of ADR-021:
- **First the line:** infantry, until there is one division for each front province and one for the capital.
- **Then, of every four divisions,** the last is armour, motorised infantry or artillery, whichever it has least of. The rest is infantry.
- **Against armour,** when at least a quarter of the enemy divisions at its front are armoured, the first of every four is anti-tank, also while the line is still being filled.
- **Saving up:** it waits for a type only if it earns the price within 10 days. Otherwise it leaves that type out and builds infantry. So Denmark builds anti-tank guns (20 steel, at 2 a day) but no artillery.

**Where they go**
- **Anti-tank** divisions share the front provinces by the number of armoured divisions next door. Without armour they stand where infantry would. One division that stands in the capital stays there, also when another is on its way to it.
- **Artillery** goes to the most threatened front province where another division stands, and one division always stays with it. Alone, it moves to such a province, or to the capital when there is none.
- **Guns shell** the strongest enemy next door, and change target only when another is clearly stronger. When enemy guns shell them, they fire back at those guns first, until these are worn down to 70%. Guns in several provinces get return fire in one of them only. The AI's guns turn back to them only when these are above 75% again: a gun recovers 1% between two runs of the AI, so a narrower margin makes them turn every 6 hours.
- **Counterattacks** count the guns that shell the target, like the odds on the map (ADR-034). The AI also pulls back when the odds are even only because of the guns. Guns take no losses, so such a battle would go on until every division is worn out.
- **Shelled divisions stay.** Shelling is no reason to leave, and they go only where they would have gone anyway. Holding them where they are would let one gun pin down a whole stack.

**What it sees:** `Ai.seen` gives the enemy divisions in and next to a country's own ground. What the AI builds, where its divisions go, what its guns shell and whom it counterattacks all follow from that. Once a battle has begun it uses the odds of that battle, as the player does. Hidden divisions limit it (ADR-039). Fronts use it too, through `Ai.threat`.

`make balance`, before and after, as days and strength lost in divisions, with unseen seeds (101 to 105) in brackets. All games were won unless noted.

| Attack | Before | After |
| --- | --- | --- |
| Poland, one army | 65.3 days, 9.9 lost (70.7, 12.6) | 67.9 days, 11.9 lost (67.6, 12.1) |
| Poland, four armies | 31.1 days, 6.3 lost (32.2, 7.4) | 34.6 days, 7.2 lost (34.8, 8.0) |
| Poland, charge | 42.1 days, 17.8 lost (41.7, 18.0) | 38.8 days, 16.4 lost (44.5, 18.7) |
| Antwerp, 5 divisions | 7.8 days, 1.7 lost (7.9, 1.8) | 7.3 days, 1.1 lost (7.3, 1.1) |
| Antwerp, 7 divisions | 6.5 days, 1.6 lost (6.6, 1.6) | the same |
| Liège, 5 divisions | 27.4 days, 3.9 lost (27.4, 4.0) | 25.6 days, 3.5 lost (25.6, 3.4) |
| Liège, 7 divisions | 20.9 days, 1.6 lost (21.0, 1.7) | 20.4 days, 5.2 lost (25.3, 6.7) |
| Belgium, 5 divisions charge from the border | never won | the same |
| Belgium, 5 divisions charge from home | 8.9 days, 3.7 lost (8.9, 3.8) | never won |
| Belgium, 7 divisions charge from the border | 6.6 days, 2.4 lost (6.7, 2.4) | 11.3 days, 2.7 lost (11.3, 2.7) |

One army against Poland varies a lot from game to game. Over 16 more seeds (201 to 216) it takes 71.9 days and 14.9 divisions instead of 68.7 and 11.5, and wins every time.

**Consequences:**
- **Why the line comes first:** with the mix from the first division on, Poland and Belgium saved up for motorised divisions while the enemy was already marching. In a trial, a charge then took Poland in 18 days with 7.8 divisions lost, faster and cheaper than a plan.
- When Germany attacks by plan with one in four divisions armoured, 18 to 24% of what Poland, France and Britain build is anti-tank. Against a charge it is 3 to 5%.
- An army can draw anti-tank guns away by moving its armour, as they follow it.
- Poland, the Netherlands and Belgium can build tanks, but only once 30 oil has piled up.
- A run of the AI on the 1939 map takes about 6 ms instead of 5 on the server, once every 6 hours of game time.
- Saves keep version 14, as nothing new is stored.

## ADR-039: You don't see every enemy
**Decision:** what a country knows of the divisions of others depends on where it and its allies stand (#167).

| Province | What you see |
| --- | --- |
| Held by you or an ally, or with your divisions in it | everything |
| Where you or an ally fight, or shell | everything |
| Next to your ground or divisions | roughly how many: a few (1–2), several (3–5) or many (6 or more) |
| Further away | nothing |

It is the same at war and at peace, and for the computer's countries.

- **One place:** `Sight` answers what a country sees. The counters, panels, odds, plans, fronts and the AI all ask it. Tests change a hidden division and find no difference in the odds, a plan or the AI's orders.
- **Odds** on divisions you can't make out count the most the size allows (many counts as 8), as full-strength infantry, and say "estimate". From the first shot they are exact.
- **Plans** work with the same estimate. A target out of sight shows "Not visible" instead of odds.
- **Allies share** what they see. Otherwise an ally's battle next to you would be hidden while your divisions may join it.
- **Shelling shows** who is there, but only once the shells have fallen. An order alone shows nothing, or you could order, look and cancel. Guns that only fire back at enemy guns see nothing more. A plan that waits for its guns needs this: an estimate stays at full strength, so the odds would never get better.
- **Enemy guns** that shell you are seen, and so is a division that has crossed onto your ground.
- **On the map** counters fade in and out of sight, so nothing seems to jump.
- **A light veil** lies over ground you see nothing of (#215), under the borders and names. Ground where you see roughly how many stays bright: the grey counters tell those apart.
- **Saves** keep version 14. What a country sees follows from where divisions stand and from what its guns shelled in the last hour, which is saved with them. Older saves load without it.

`make balance`, before and after, as days and strength lost in divisions, with other seeds (101 to 105) in brackets. All games were won unless noted.

| Attack | Before | After |
| --- | --- | --- |
| Poland, one army | 66.3 days, 12.6 lost (64.4, 10.3) | 93.1 days, 14.0 lost (81.3, 10.6) |
| Poland, four armies | 35.2 days, 7.3 lost (35.6, 7.7) | 36.8 days, 7.6 lost (36.2, 8.8) |
| Poland, charge | 38.8 days, 16.4 lost (44.5, 18.7) | 39.2 days, 17.9 lost (39.6, 18.2) |
| Antwerp, 5 divisions | 7.3 days, 1.1 lost (7.3, 1.1) | 9.1 days, 2.2 lost (9.1, 2.1) |
| Antwerp, 7 divisions | 6.5 days, 1.6 lost (6.5, 1.6) | 7.0 days, 1.1 lost (7.0, 1.1) |
| Liège, 5 divisions | 25.6 days, 3.5 lost (25.6, 3.4) | 23.5 days, 2.4 lost (23.5, 2.4) |
| Liège, 7 divisions | 20.4 days, 5.2 lost (25.2, 6.6) | 28.4 days, 3.5 lost (28.5, 3.8) |
| Belgium, 5 divisions charge from the border | never won | never won |
| Belgium, 7 divisions charge from the border | 11.7 days, 2.8 lost (11.7, 2.8) | 11.3 days, 1.9 lost (11.3, 1.8) |
| Belgium, 9 divisions charge from the border | 5.9 days, 1.3 lost (5.9, 1.4) | 10.9 days, 1.6 lost (10.9, 1.6) |

One army against Poland, 16 more seeds (201 to 216): 68.8 days and 13.5 divisions before, 90.0 and 15.0 after, all won.

**Consequences:**
- Estimates are careful: 2 of your divisions against a single one count as 2 against 2. An attack that would win can say "poor odds".
- One army against Poland takes about three weeks longer. Four armies take as long as before. In three simulated wars against Poland, France and Britain, Germany won 34 and 79 days later and once 55 days earlier.
- Good odds on an estimate can still turn out poor, when the few or many divisions are armour or more than 8.
- The AI reacts to armour only where it sees it: on its own ground, in a battle, or under its guns.
- News still says which provinces fall and who capitulates, also out of sight.
- With hidden types, the computer builds fewer anti-tank guns: 3 instead of 22 in one simulated war, 4 instead of 24 in another. ADR-041 solves this.
- Speed on the server: laying out 200 divisions takes 0.1 ms per frame instead of 0.2, as fewer are drawn. An hour of game time costs the same, one in which the AI runs 1 to 2 ms more.

## ADR-040: Names are printed on the map
**Decision:** province and country names are part of the map (#76). `tools/map_names.py`, run by `make map`, gives each a `label` in `provinces.json` and `countries.json`: where its baseline starts, its angle and its font size, in map pixels. The game only draws them.

- **Fit:** the largest straight name whose letters stay inside the shape, 2 map pixels clear of its border, over angles of up to 80 degrees either way, so never upside down. A slanted name must be clearly larger than a level one to win, so round provinces read level and long ones follow their long side. Province names are 10 to 30 map pixels, country names 10 to 260. If 10 doesn't fit, the name is 10 and sticks out.
- **Units** stand on top of names and nothing moves out of the way. Where there is room, a name is placed beside the spot where a counter stands, if that costs it at most 30% of its size.
- **Countries** cover their 1939 provinces (ADR-012), so their names don't move with conquests.
- **Zoom:** country names show far out and fade between zoom 0.5 and 0.68; a province name appears once its letters are 16 to 21 pixels on the screen, both scaled by the screen's density. A country name under 8 pixels isn't drawn, and from 9 it shows fully: Luxembourg's never shows, only its province name closer in.
- **Drawing:** all letters are one mesh that reads a distance field of the font, so they are sharp at every zoom, cost one draw call, and need no work while panning. Drawing them as normal text cost about 8,000 separate rectangles a frame.
- **Cities:** city names and dots are gone; messages always used province names. A star marks each capital, under the counters.
- **Font:** Old Standard Bold, after the book and atlas type of around 1900. Lars chose it over Cabin Condensed and Barlow Condensed for its old look (#205). Its thin strokes faded in small letters, so the shader draws every edge a third of a screen pixel wider. SIL Open Font License 1.1, from https://github.com/google/fonts (`ofl/oldstandardtt`, commit ba5b6e57), unchanged. The licence is `game/fonts/OFL.txt` and ships in the APK.

**Consequences:**
- A new font, province or name means running `make map` again, as the fit depends on the letters' widths. The build stops if the font lacks a letter.
- `provinces.png` and the IDs are unchanged, so saves keep loading.
- Straight names leave long, bent countries partly empty. Curved names are #77.

## ADR-041: Armoured cars scout
**Decision:** armoured cars enter an enemy province without a battle, show what is there and take no ground (#168).

| | Armoured cars |
| --- | --- |
| Attack soft/armoured, defence | 2/1, 2; an armoured target |
| Speed | 80 km a day, off the road slowed down like trucks |
| Cost | 10 manpower, 15 steel, 10 oil, 3 days |

- **Reach:** one province beyond ground you or an ally hold. When that ground falls, they drive home over the road.
- **On enemy ground they count for nothing but sight:** no battle, no capture, no blocked road, not in the odds or as a garrison. `GameState.scouting` says when that is. At home they defend like any division.
- **Sight** follows from ADR-039: everything in their province, rough numbers around it, for allies too.
- **Being caught:** every 6 hours, 10% for each enemy division there, 50% at most, and then double when enemy armoured cars are among them. In a day that is 34% for one division, 59% for two and 76% for three. It costs 40 strength, and they drive back over the road to where they came from. A third catch in a row destroys them.
- **Shelling without scouts does half damage**, also when guns fire back at guns. Guns that support an attack do full damage, as the attackers see the target.
- **Guns still see what they shell** (ADR-039), so a plan with guns never waits for an estimate that can't get better. Without scouts it only waits longer.
- **Plans, fronts and reinforcements leave armoured cars alone.** The player sends them by hand.
- **The AI** builds one at most. It hunts enemy scouts on its own ground, else it looks for armour in the enemy province next door with the most unknown divisions, and stays where it finds some. It sets out above 80 strength and goes home at 40.
- **Anti-tank guns:** the AI now looks at the share of armour among the divisions it can make out. Unknown ones counted as infantry, which hid the armour its scouts found.
- **Germany and France** start with one, in place of the infantry in Vienna and Marseille, far from the fronts.
- **Saves** keep version 14, as nothing new is stored: `back_from`, which every division has, says where scouts came from.

What scouts bring:

| | Without | With |
| --- | --- | --- |
| 2 batteries wear 1 division in Liège down to 70% | 12 hours | 7 hours |
| 3 divisions | 36 hours | 24 hours |
| 5 divisions | 59 hours | 51 hours |
| 8 divisions | 94 hours | 86 hours |
| Poland, one army, scouts sent to the plan's next target (16 games) | 83.5 days, 12.6 lost | 65.3 days, 8.6 lost |
| Over Liège, 5 divisions and 2 batteries (6 games) | 19.2 days, 1.9 lost | 20.1 days, 4.6 lost |
| Over Liège, 7 divisions and 2 batteries | 16.9 days, 2.5 lost | 16.4 days, 4.7 lost |
| Over Liège, 12 divisions and 2 batteries | 11.9 days, 1.1 lost | 11.3 days, 1.7 lost |

The losses, in divisions, include those of the scouts. Against more than three divisions they are soon caught.

`make balance` and more games, before (ADR-039) and after, with the scouts left at home, as days and strength lost in divisions. Other seeds (101 to 105) in brackets. All games were won unless noted.

| Attack | Before | After |
| --- | --- | --- |
| Poland, one army | 93.1 days, 14.0 lost (81.3, 10.6) | 78.7 days, 9.9 lost (83.5, 14.2) |
| Poland, one army, 16 more seeds (201 to 216) | 90.0 days, 15.0 lost | 83.5 days, 12.6 lost |
| Poland, four armies | 36.8 days, 7.6 lost (36.2, 8.8) | 42.7 days, 7.8 lost (55.8, 10.5) |
| Poland, charge | 39.2 days, 17.9 lost (39.6, 18.2) | won 3 of 5 (4 of 5) |
| Antwerp, 5 divisions | 9.1 days, 2.2 lost (9.1, 2.1) | 10.3 days, 3.3 lost (10.8, 3.4) |
| Antwerp, 7 divisions | 7.0 days, 1.1 lost (7.0, 1.1) | 6.9 days, 1.0 lost (6.9, 1.0) |
| Liège, 5 divisions | 23.5 days, 2.4 lost (23.5, 2.4) | 24.1 days, 2.8 lost (25.4, 3.0) |
| Liège, 7 divisions | 28.4 days, 3.5 lost (28.5, 3.8) | 27.2 days, 2.4 lost (31.1, 2.7) |
| Liège, 5 divisions and 2 batteries | 19.2 days, 1.7 lost | 19.2 days, 1.9 lost |
| Liège, 7 divisions and 2 batteries | 19.0 days, 1.1 lost | 16.9 days, 2.5 lost |
| Liège, 12 divisions and 2 batteries | 11.9 days, 1.8 lost | 11.9 days, 1.1 lost |
| Belgium, 5 divisions charge from the border | never won | never won |
| Belgium, 7 divisions charge from the border | 11.3 days, 1.9 lost (11.3, 1.8) | 6.5 days, 1.5 lost (6.5, 1.5) |
| Belgium, 9 divisions charge from the border | 10.9 days, 1.6 lost (10.9, 1.6) | 6.3 days, 1.4 lost (6.2, 1.4) |

In five simulated wars of Germany against Poland, France and Britain:

| Germany's way, seed | Before | After | Anti-tank of all the enemy built, before | After |
| --- | --- | --- | --- | --- |
| Plan, two armies, 2 | won on day 188 | won on day 150 | 3 of 82 | 10 of 54 |
| Plan, one army, 13 | won on day 343 | won on day 274 | 4 of 153 | 18 of 113 |
| Plan, one army, 33 | won on day 289 | won on day 283 | 8 of 133 | 22 of 119 |
| Charge, 3 | stuck in France | won on day 144 | 0 of 8 | 4 of 50 |
| Charge, 23 | won on day 145 | won on day 152 | 2 of 48 | 8 of 46 |

**Consequences:**
- **The infantry division from Vienna is missed.** A charge into Poland now fails in 3 of 10 games, as Poland has time to build. Four armies by plan take 12 days longer. With the old starting divisions and all else the same, the charge wins 10 of 10 and four armies take 38 days, as before. Plans win every time.
- Scouts pay off most for a plan: they replace estimates by real numbers, so it attacks sooner.
- The AI builds as many anti-tank guns against a plan as before enemies were hidden: 16 to 19% of its divisions, against 18 to 24% then. Without the change in how it counts, scouts alone gave 0 to 6%.
- An AI run on the 1939 map takes about 1 ms longer, mostly for the route of a scout that sets out. Its budget in the tests is 9 ms instead of 8.

## ADR-042: The last division waits for its relief
**Decision:** a computer country no longer empties a front province because another division is on its way there (#211).

A division on the march counts as a defender of the province it is going to. That is right for sharing out divisions, but the one that stood there could leave at once, days before the other arrived. The rule, in `Ai.spread`:

- **Spare divisions go first.** The only division that stands in a province next to the enemy is considered after all others.
- **With relief on the way,** it leaves only when the relief arrives before it has crossed into the next province itself.
- **Without relief,** it leaves only for a province that needs it more, where no division stands or is on its way. With relief that comes late it may not do that either.

It is the same for every type that holds ground. Artillery and armoured cars (ADR-041) neither hold a province nor relieve it, also when they stand in it, so scouts that set out never leave one empty. The rule has no number to tune, and needs nothing new in a save (version 14).

**Only for the computer.** `Fronts` uses `spread` too, but the fronts of the player stay exactly as they are. The player sees those and can move a division by hand, and plans were balanced with them.

Six German tank divisions walk into every empty province next door for 60 days. Against the Netherlands they start in pairs in Dortmund, Essen and Düsseldorf:

| Against | Before | After |
| --- | --- | --- |
| Netherlands | beaten in 4 days | holds, 5 provinces |
| Poland | 17 provinces left, 10143 empty province-hours | 27 left, 9276 |
| France, Belgium, Denmark | hold | the same |
| Portugal (Spanish tanks) | beaten in 10 days | the same: it has one division |

The Netherlands is not safe from every raid. Of the ten ways to put three pairs of tanks in the five German provinces next to it, it fell in all ten before, and in six after: every start with a pair in Emden. It starts with two divisions, too few to hold back any.

When the tanks stand still for 90 days, front provinces next to them are empty for 3891 province-hours in Poland (4072 before) and 0 in France (221). The rest in Poland is mostly from new front provinces that nobody has reached yet.

`make balance`, before (with the armoured cars of ADR-041) and after, as days and strength lost in divisions. Poland and Liège with 5 and 7 divisions: 10 seeds (1 to 5 and 101 to 105). The rest: seeds 1 and 101. All games were won unless noted.

| Attack | Before | After |
| --- | --- | --- |
| Poland, one army | 81.1 days, 12.0 lost | 64.6 days, 8.8 lost |
| Poland, four armies | 49.3 days, 9.2 lost | 37.3 days, 7.2 lost |
| Poland, charge | won 7 of 10 | won 1 of 10 |
| Antwerp, 5 divisions | 10.6 days, 3.3 lost | 9.3 days, 3.0 lost |
| Antwerp, 7 divisions | 6.9 days, 1.0 lost | 6.9 days, 1.1 lost |
| Liège, 5 divisions | 24.8 days, 2.9 lost | 24.6 days, 3.2 lost |
| Liège, 7 divisions | 29.2 days, 2.6 lost | 37.8 days, 4.7 lost |
| Liège, 9 divisions | 15.1 days, 1.9 lost | 15.0 days, 1.4 lost |
| Belgium, charges | 5 divisions never win, 7 or more always | the same |

**Consequences:**
- Charging at Poland nearly always fails now: with 10 more seeds (401 and up) it won 3 of 20, against 14 of 20 before. In a lost game that was followed day by day, Poland had all 34 provinces back by day 70 and Germany had 2 or 3 divisions left. A plan still always wins.
- In a trial without "spare divisions go first" the charge won 10 of 10, but the Netherlands still fell in 4 days: the last division on the border left for Amsterdam while a spare one stood in The Hague.
- **Exception to ADR-038:** anti-tank guns don't always follow the armour. When one is the last division in its front province, it may not go to a province that infantry already holds, and the infantry doesn't swap with it. With six tanks at Bas-Rhin, the only French anti-tank division waited next door in Moselle until day 23. Before, it was there on day 4, but Moselle stood empty for 6 days.
- Relief that arrived can leave again at once, for an empty province in more danger. In two charges Gdynia stood empty for 349 and 411 hours that way.
- A counterattack may still empty a province: taking ground back goes first.
- Divisions don't turn back and forth: in 60 days with tanks next door, Poland, the Netherlands and France gave 31 marching orders instead of 37, none of them back to where the division came from.
- **A quiet border holds new divisions, also while the capital is falling.** A new Belgian division in West Flanders, next to the Netherlands, now stays there instead of leaving for the front.
- **Seven divisions over Liège were slower than five** with this rule alone, about 40 days against 23, which goes against ADR-025. Because of that division, Brussels fell sooner, to a worn army with Liège empty behind it, and Belgium took both back. Since divisions on taken ground stay ahead (#218, ADR-034), seven need 18.9 days and five 24.8 (10 seeds). With the starting divisions in 25 other places, seven still need about 2 days more than five (23.3 against 21.3), 3 on main before both changes. The tables above are from before that.
- A run of the AI takes 5 to 8% longer on the 1939 map, and about 14% longer on day 40 of a war against five countries.

The notes on Moselle, Gdynia, marching orders, speed and the lost game were measured before the armoured cars came in.

## ADR-043: The computer attacks for its war aims
**Decision:** a computer country with a war aim attacks with the armies, plans, odds and sight of the player (#197). It gets no extra divisions. Lars chose that a good player can save Poland, but that it should be hard.

- **War aims** are steps per country in `scenario_1939.yaml`, each with the countries it is against. A step starts when all countries of the one before have capitulated. A date can be added to a step later (#198). Now there is one: Germany against Poland. A country without an aim left, or without a war against it, defends (ADR-021).
- **Home first:** one division stays in the capital, and as many at the borders with other enemies as they have provinces, or half the enemy divisions seen there if that is more. The rest joins the attack, nearest first. New divisions fill up the guard before they join.
- **Armies:** one for every three spare divisions at the start, four at most, each with a part of the border. Once a day new divisions join the smallest, and every plan is filled up to four targets towards the enemy's capital. That is how the scripted player of `make balance` already played, so both now use `Offensive.command`.
- **A part of the front that is cut off is skipped,** such as East Prussia until the corridor falls: a division goes to the province that needs it most of those it can reach, like those of a country with allies (ADR-037). Otherwise up to 7 divisions stood still far from the front for weeks. For a player without allies only divisions in the rear skip it (ADR-037).
- **Defence stays with `Ai`:** divisions in an army count as defenders of the province where they are, but only `Fronts` moves them. When the goal has fallen, the armies are disbanded and their divisions defend.
- **An hour of its own:** orders come in the first hour of the day, and each army moves in another hour, never in that of the defence or the player's armies. An order by the player now runs only the armies of the player, or every tap would give the computer an extra turn.
- **News:** "Under attack: Poznań" when a battle starts in a province the player holds, and "Lost to the enemy: Gdynia" when the player loses one, as an empty one falls without a battle. The second comes with the note in the diary (ADR-044). The fall of the player's capital has the front page instead, or the message when front pages are off.
- **Saves** keep version 14. The war aims are a new field. A game saved before has none, so there the computer keeps defending.

Poland against the computer's Germany (`make balance`, `--only=defence`), 16 games. The seed also moves each starting division of both to a province next door or not, as it hardly changes a war otherwise. After 180 days Poland counts as saved:

| Poland | Saved | Falls on day | Germany loses, in divisions |
| --- | --- | --- | --- |
| Does nothing | 0 of 16 | 28 to 65, 40 on average | 6.9 |
| Defended by the computer | 2 of 16 | from 40 | 30.5 |
| The same, all it has spent on infantry | 3 of 16 | from 50 | 31.1 |

Scripted as a player in 6 of those games: infantry every day, two or three divisions in Warsaw and the rest along the border lasts 51 days on average, about 1.5 times as long as doing nothing. Taking lost provinces back as well saves Poland in 1 of 6, and otherwise lasts 49 to 109 days.

**Why Germany builds no more than others while it attacks:** its army has the size of ADR-021, 1.5 divisions for each front province. Four games each with another size, measured before divisions skipped a part of the front they can't reach:

| Divisions per front province | Does nothing | Defended by the computer | And all spent on infantry |
| --- | --- | --- | --- |
| 3 | day 34 | day 69, never saved | day 66, never saved |
| 1.5 | day 37 | day 103, never saved | 1 of 4 saved |
| 1 | day 41 | 2 of 4 saved | 3 of 4 saved |

**Consequences:**
- The goal for a Poland that does nothing was day 20 to 45. The average is within it, but 3 of 16 games take up to three weeks longer. In the one looked at, one of the two armies waited a month for good odds at its first target.
- **The own border behind the armies is mostly empty:** about 70% of the time for the provinces next to Poland. A Poland that sends its divisions into those holds 8 to 16 German provinces at most. It still fell in 3 of 3 games, on day 69 to 107. Divisions then stay home to take the ground back.
- With Germany as the player nothing changes: `make balance` gives the same numbers for Poland as before.
- **Speed:** against a Poland that fights back, an hour with an army's turn takes 7 to 12 ms on the server, 17 to 26 ms at the 95th percentile and 28 to 61 ms at worst. The hour of the defence is as slow or slower. The time goes to the routes and forecasts of one army, so more hours don't split it (#204).
- In 8 games of `make simulate` with Poland or France as the player no rule was broken.

## ADR-044: The war diary and the front page
**Decision:** a tap on the date, marked with a small arrow, opens a diary of the war (#199). A tap on a line closes it and goes to the place on the map. The clock stands still while it is open.

- **What is in it:** your own battles, provinces you took or lost, and scouts you lost. Also every declaration of war and capitulation, as those are public. What others take from each other isn't in it, and nothing about divisions you can't see.
- **Capitulations** are one line. The provinces that change hands with them are left out.
- **In the state:** `GameState.news` holds facts, such as who fought and what each lost. The view turns them into sentences. A battle also keeps who the enemies were, because an ally that capitulates later would otherwise count as one.
- **Saves** keep version 14. The news is saved with the game, at most the newest 300 notes. Older saves load with an empty diary.

**Front page:** when a war starts, a capital falls or a country capitulates, a newspaper page comes up and the clock stops until you tap it away.
- **Everybody hears** these three, also between other countries. Such notes go out as a `headline` event.
- **One page per game hour.** Your own country's bad news leads, then capitulations, capitals and wars.
- **It waits** while a finger is on the screen or a menu, question or the diary is open. Your selection and plan stay as they were. It ignores taps in the first half second, so a tap meant for the map doesn't close it unread.
- **The switch** is in the diary and holds for the device, not for one game (`user://settings.cfg`).
- **No newspaper's name** is on it, only "Extra edition". `Press` writes the texts: what happened and what it means in the game, without praise.

## ADR-045: Germany turns west
**Decision:** when Poland has fallen, the computer's Germany attacks the Netherlands and Belgium, neutral until then, both on the same day (Lars, #197). France follows when one of them has fallen. If Poland is saved, or the player leads Germany, nothing of this happens.

- **One more step** in the war aims (ADR-043): the Netherlands, Belgium and France, in that order. A country attacks the first two of a step that are left. An ally of the attacker is skipped.
- **Not Luxembourg:** Liège borders both Düsseldorf and Saarbrücken, so the way into Belgium doesn't need it. It has no division, and stays neutral.
- **First the armies, then the war:** each neutral country gets an army and a plan first. War is declared when three quarters of those divisions stand at its border, 25 to 45 days after Poland's fall in the games below. That test is one function, `Offensive._is_ready`, which a date can replace (#198). With half of them there, war came 8 and 15 days earlier in two games, but an idle Belgium held out 15 to 19 days instead of 7 to 10, so it won almost no time.
- **What the player sees** of it is what ADR-039 shows of every country: roughly how many divisions stand next door.
- **The guard:** Germany has no enemy in the east once Poland has fallen, so only the division in Berlin stays. The guard at the French border follows the rule of ADR-043.
- **Divisions** without an army go to a country that has none yet, in turn the nearest one to each. A lone army with six divisions or more splits up, as the divisions that come free arrive one by one and one army takes one province at a time.
- **News:** both declarations share one front page (ADR-044). With front pages off, a war that another country declares is a message.
- **Saves** keep version 14. A game saved with only the aim against Poland keeps that one.

8 games each, all with Poland played by the computer and with other starting places. In one of them Poland held, so that the Netherlands and Belgium were never attacked. Goals are those of the design in #197:

| | Goal | Result |
| --- | --- | --- |
| Idle Netherlands | falls within 14 days of the attack | 4 to 8 days |
| Idle Belgium | the same | 7 to 14 days |
| Netherlands or Belgium, played by the computer | holds 21 days | **not reached:** 5 to 11 and 11 to 17 days |
| Netherlands or Belgium, all income spent on infantry from the first day | holds 21 days | never fell, over 60 days or more |
| The same, only from Poland's fall on (5 games each) | holds 21 days | never fell, over 60 days or more |
| Idle France | falls between day 90 and 180 | day 150 to 203, 178 on average; **5 of 8 after day 180** |
| France, played by the computer | stands on day 180 in half of the games | 7 of 8, two of those fell by day 206 |

**Consequences:**
- **The computer builds nothing while it is at peace** (until ADR-048), so its Netherlands and Belgium meet the attack with two and three divisions. That is why they miss the goal.
- **A player who builds has a close fight** in the Netherlands or Belgium. In the table the computer moves the divisions and strikes back, and then it never fell. A scripted Netherlands that only stands at the border did worse, one game each: building from Poland's fall it fell after 17 days, and building from the attack it still stood after 45. Left where they are built, the divisions hold for 6 days. Germany gets no extra divisions to change that.
- **The date depends on Poland.** Played by the computer it falls between day 37 and 113, so the west is attacked between day 63 and 150. That makes France fall late: the road west and the conquest itself take about a month and two months.
- A France that spends all it has on infantry has over 140 divisions by day 180. Poland then held in 3 of 8 games, until day 240, as Germany guards against what it sees.
- **Speed:** an army's hour in the west takes 4 to 13 ms at the median on a busy server, as in Poland. The worst took 14 to 69 ms, but 171 ms against that largest France, where the hour of the defence took up to 272 ms (#204).
- Poland against Germany plays as before: `make balance --only=defence` gives the same numbers for an idle Poland in 10 games.

## ADR-046: Divisions need supplies
**Decision:** a division that is cut off gets weaker (#200), so surrounding an enemy is worth as much as beating it.

- **Supplied** is a division that can reach a capital or factory over ground of its own country and its allies. The capital or factory may be an ally's, such as those of France for the British there, but its owner must still hold it: a captured factory supplies nobody.
- **Loose parts** have a source too: Kaliningrad for East Prussia and Lisburn for Northern Ireland, which are factories already. Cagliari (Sardinia), Corse-du-Sud (Corsica) and the Balearic Islands get a port, `ports` in `overrides.yaml`, that does nothing else.
- **What it costs:** nothing in the first 2 days, so a short break in the line does no harm. Then a division no longer recovers and loses 5 strength a day, down to 30%, and 5% of its attack a day, down to half. That holds for what it does to an attacker as well. It never disappears by itself.
- **Contact** brings recovery and the full attack back at once. The strength comes back at the normal pace.
- **Everybody plays by it.** The odds count it on both sides, so the map, plans and the computer do too. They count it as it is now, not how it goes on during a march. A division you can't make out counts as supplied.
- **The computer's attack goes on** when it cuts itself off, as taking the capital ends the war sooner than going back. Making its armies restore contact first cost Germany far more wars (below). The player's plans stay as drawn too: the message tells the player.

**What the player sees:** a red sign on the counter, for divisions you can see, and how long they have been cut off when you tap them. When your own are cut off for 12 hours, a message and a line in the diary say where. The panel of a province says when it gets no supplies, which follows from the map alone. The battle panel names it as a reason.

**In the state:** each division counts its hours without supplies (`cut_off`). Saves keep version 14; in older ones everybody starts at 0. Which provinces are supplied is worked out once per country and only again when ground changes hands.

**Measured** against the computer's Germany, with the same seeds before and after:

| | Games | Before | With supplies |
| --- | --- | --- | --- |
| Poland idle | 8 | 0 saved, 37.9 days | the same |
| Poland defended by the computer | 16 | 2 saved, 96.7 days | 4 saved, 99.8 days |
| Poland spends all on infantry | 16 | 4 saved, 106.0 days | 5 saved, 110.1 days |

With armies that restore contact whenever the odds there are good, the last two became 7 and 8 saved of 16. A division in a pocket is an easier target: 3 infantry against 3 on plains have poor odds on day 2, even odds on day 4 and good odds on day 7.

## ADR-047: Seasons and mud
**Decision:** the date sets one season for the whole map, and that sets how fast divisions march and recover (#203).

| Season | Speed | Recovery |
| --- | --- | --- |
| Dry: May to September | full | full |
| Mud: October, November, March, April | tanks, trucks and armoured cars 80%, the rest 90% | full |
| Winter: December to February | everyone 75% | half, a quarter in mountains |

- **From the date alone:** `Seasons` holds the rules, and nothing about them is saved. Saves keep version 14, and an older game gets the season of its date.
- **One place for the speed:** `GameState.speed_effect` is what terrain and season leave of it. The computer and the player go by the same rules.
- **A change on the way** slows only the part of a march that is left. Arrival times count each season with its own speed, so a division arrives in the hour it was said to, also after 1 October. The odds use those times. They count recovery as it is now, as the difference is at most an eighth of a strength point an hour.
- **Routes stay the same:** a season slows a type down by the same share on every terrain, so the fastest route is still the fastest.
- **On the screen:** the season is the second line of the date button. A message comes a week ahead and on the day itself. Winter has a light layer of snow, drawn in the shaders of the map and its symbols, under the veil.
- **For testing:** "Skip season" among the debug buttons moves the date to the next season. Nothing else happens in between.

**Half the mud of the proposal in #203** (which had 60% and 80%). Together with supplies (ADR-046) that held Germany in Poland so long that it hardly turned west (ADR-045). One game each on the normal start:

| Start as the Netherlands, do nothing | Poland falls on day | War in the west on day |
| --- | --- | --- |
| No seasons | 87 | 113 |
| Tanks 40% slower, the rest 20% | 173 | after 200 |
| Tanks 20% slower, the rest 10% | 105 | 142 |

Poland against the computer's Germany, as in ADR-043, seeds 1 to 8 with and without seasons, **still with the mud of the proposal**:

| Poland | Games | Saved before | Saved now | Falls on day, before | Now |
| --- | --- | --- | --- | --- | --- |
| Does nothing | 8 | 0 | 0 | 28 to 63, 38 on average | 28 to 77, 41 on average |
| Defended by the computer | 8 | 0 | 2 | from 40 | from 43 |
| The same, all it has spent on infantry | 7 | 1 | 4 | from 55 | from 77 |

**Consequences:**
- A Poland that does nothing always fell. One that is defended is clearly safer than before, more than ADR-043 meant with "hard". With this few games the shares are rough. That is one more reason for half the mud, which hasn't been played on these seeds.
- The first month plays exactly as before.
- **Speed:** the average hour takes as long as before, within the noise of the server.

## ADR-048: Divisions cost upkeep
**Decision:** a division costs 1 manpower a day, and a stock holds at most 30 days of income (#198, #189). An army is as large as its country can keep, whoever plays it.

| | NLD | BEL | POL | FRA | GBR | ITA | DEU |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Divisions it can keep in 1939 | 8 | 8 | 19 | 44 | 35 | 33 | 56, and 73 with Poland |
| Full stock of manpower | 241 | 253 | 591 | 1328 | 1058 | 1016 | 1708 |

- **Upkeep** goes by strength: a division at 60% costs 0.6. Divisions on order cost nothing yet. It is taken once a day, with the income. Steel and oil have no upkeep.
- **Too many divisions** live on the stock first. When that is empty none of the country's divisions recover, and each loses 1 strength a day, down to 30%. As weaker divisions cost less, the army settles at what the country can pay. No division disappears by itself, and new ones can still be ordered with the little there is.
- **Ground** counts at once: what is taken gives half its income and so keeps half as many, until its country capitulates and it counts in full. Lost ground keeps none. A country that capitulates has no divisions left to pay.
- **A full stock** gets nothing added. What is above it, in an older save or after losing ground, stays until it is spent.
- **The computer** builds no further than it can keep. In peace, a country that has a war aim, or is somebody's, builds up to half of that: 4 divisions for the Netherlands and Belgium, which built none before.
- **The player sees** the income after upkeep in the bar, or "full" when the stock is and doesn't go down. The factory panel says how many divisions there are, on order, and can be kept. A message and a line in the diary come 10 days before the manpower runs out and when it has, each at most once a month.
- **Saves** keep version 14. A very large army in an older one uses up its stock and then weakens by 1 a day, with those messages.

**The normal start**, the only one a player gets, with a player who does nothing and the mud of ADR-047, one game each:

| | Poland falls on day, before | With upkeep | War in the west on day, before | With upkeep |
| --- | --- | --- | --- | --- |
| Netherlands | 105 | 87 | 142 | 122, and falls 21 days later |
| France | 87 | 82 | 123 | 136 |

**A Netherlands that builds infantry up to 8 divisions**, on the same start, one game each. The eighth stood there on day 59, Poland fell on day 87 and Germany attacked on day 121:

| | Falls after the attack |
| --- | --- |
| Spread over the country, takes lost ground back | 30 days |
| Only stands at the border | 21 days |

**Other starts**, 12 games, **still with twice that mud**:

| | Before | With upkeep |
| --- | --- | --- |
| Poland, played by the computer, seeds 1 to 4 | 1 saved, 126 days | 1 saved, 115 days |
| Poland spends all on infantry, seeds 1 to 4 | 3 saved, 154 days | 2 saved, 134 days |
| Netherlands builds infantry up to 8 (up to 16 once Poland falls), 3 seeds | not played | falls 12, 15 and 37 days after the attack |
| Germany spends all on infantry, 1 seed | not played | 67 divisions on day 100, never short |

A saved Poland counts as 180 days. The Dutch divisions are led by the computer.

**Consequences:**
- **The Netherlands** lasts 12 days or more when it builds, against 4 to 8 when idle (ADR-045). That is a chance: on the normal start with today's mud it reached the goal of 3 weeks both times, on other starts with the old mud once in 3 games. Spending all it had on infantry, without upkeep, it never fell.
- **It takes the Dutch 2 months to get 8 divisions,** as each one leaves less for the next. With 8 nothing is left over, so the 16 for a short time that the design had in mind never came: only a player who saves with a small army gets above 8.
- **A Netherlands that does nothing** still stood for 3 weeks on the normal start, longer than the 2 weeks of the goal. With weak spots (ADR-050) it falls after 1 week.
- **Poland** is a little harder to save, but with 4 seeds that is within chance. Half the mud should help Germany further; these seeds haven't been played with it.
- **Germany** isn't held back: played by the computer it stops at about 40 divisions of the 56 to 73 it can keep.
- **Speed:** the computer's run at midnight takes 1 ms longer (10 instead of 9), as the Netherlands and Belgium now order divisions in peace. The other runs take as long as before.

## ADR-049: The map is a staff map
**Decision:** the map looks like an old paper map under a lamp (#241). Lars chose this look out of four, because the bright flat colours looked childish. It replaces the "Political Overlay" look and the symbols of ADR-023.

- **The sheet:** `tools/ground.py`, run by `make map`, draws everything that never changes into `game/data/ground.webp`: paper with folds, hills lit from the north-west, a height line every 250 metres, woods, towns, rivers, lakes and the sea floor. Countries outside the game show as darker land.
- **Sources, all public domain:** Natural Earth 10m for land, lakes, rivers and towns, and NOAA's ETOPO 2022 (15 arc-seconds) for heights and sea depth. Checksums are pinned. `make map` downloads 250 MB more, once, into `data/raw/`. The height tiles of the prototype ask for credits, so they aren't used.
- **Woods follow the game's terrain** (ADR-022), not the real ones, so the map shows what counts in battle. Hills and towns are the real ones.
- **Countries** are a thin wash over the paper, stronger along their borders. `MapBorders` has the GPU work out the distance to the nearest border in three small passes, once at the start and again when land changes owner. The map shader then needs one texture read for it instead of the 130 of the prototype.
- **Colours** in `countries.yaml` and of the armies are muted to match. Snow (ADR-047) is thinner on dark parts, so the hills show through.

**Consequences:**
- The sheet is 2 MB in the repo. In the game it is compressed for the GPU, about 10 MB in the APK and in memory.
- On a computer without a GPU a frame takes as long as with the old map. It hasn't been measured on the tablet.
- Changing a province's terrain or the map's area means running `make map` again.
- The borders of countries towards land outside the game get no stronger wash, and no snow falls there.
- Towns are those of today, so they are larger than in 1939, and some lakes are newer.
- The panels (#243) still have the old look. The counters got theirs in ADR-053.

## ADR-050: Countries that defend take one weak spot
**Decision:** a computer country without a war aim may take one enemy province next to its own ground (#197), so an attacker can't leave its own border empty for free.

- **Who:** every country the computer plays that defends, not only Poland, France and Britain. So the Netherlands and Belgium do it too once they are attacked. A country with a war aim leaves it to its armies (ADR-043).
- **One, and no further:** it takes no other while it holds enemy ground or has divisions on the way there. The province must be next to its own ground, belong to the enemy and be held by the enemy: ground that an ally lost doesn't count.
- **How strong:** the strong odds of a counterattack (ADR-034), at what the country can see. At least as many divisions must go as it knows of in the provinces around it, as it would lose the province again otherwise.
- **What stays home:** counterattacks on its own ground go first. Every province the divisions leave keeps one that holds ground, and so has every own province with a known enemy next door. An own border province with nobody opposite may be empty, as Poland always has some of those.
- **After that** the province is a part of its front like any other: the divisions stay, are joined, or go home where they are needed more (ADR-021, ADR-042). On the way there they turn back when the odds become poor.
- **Cut off there,** they get weaker (ADR-046) and fight their way back to their own ground at strong odds. Otherwise they stay.
- **Once a day,** at noon, in another run than the building.
- **Saves** keep version 14 and need nothing new.

**Measured**, with the games on the same starts. "Before" comes from ADR-046 and ADR-047 and the games behind them; those against Poland were played without seasons:

| | Games | Before | With weak spots |
| --- | --- | --- | --- |
| Normal start as the Netherlands, idle | 1 | Poland falls on day 105, war in the west on day 142 | day 84 and day 120 |
| Poland defended by the computer, seeds 1 to 4 | 4 | falls on day 80, 69 and 87, saved once | day 76, 70 and 68, saved once |
| Poland idle, seeds 1 and 2 | 2 | falls on day 28 and 30 | day 27 and 31 |
| Germany against Poland by plan with four armies, seed 1 | 1 | won in 32.8 days | 33.0 days |

**Consequences:**
- **As Germany, doing nothing on the normal start** you lose Mainz to France on day 11 and Gorzów to Poland on day 19, both empty. Nothing more is lost in 180 days.
- France puts up to 5 of its 10 divisions in Mainz, as it has the longest border with Germany.
- With this few games the shares are rough. They show no sign that Poland gets easier to save or that the west is attacked later. That it came earlier on the normal start may be chance.
- **Speed:** the run at midnight, the busiest, is as fast as before. The one at noon takes 10 to 25% longer.

## ADR-052: Objectives per country
**Decision:** Germany, France, Britain, Poland, the Netherlands, Belgium and Italy each have three objectives, and a player who reaches two of them wins (#111). Beating every enemy still wins, and is the only way for the other countries. A player who capitulates loses, whatever they had reached.

They are data: `objectives` in `scenario_1939.yaml`, with names of provinces that the map build checks and turns into IDs. The kinds:

| Kind | Done | Failed for good |
| --- | --- | --- |
| `take`: any one of these places | as soon as it is taken, also if it is lost later | never |
| `take_from_attacker`: a province of a country that declared war on the player during the game | the same | never |
| `hold`: all of these places | held on the date | not held on the date |
| `own`: at least so many provinces | on the date | on the date |
| `lose`: no more than so many of its own provinces in other hands | on the date | on the date |
| `stands`: a country that must not capitulate | on the date | when it capitulates |

- **Only the date counts.** What is lost before it can be taken back.
- **Real dates**, not days since the start, so they mean the same with another start date.
- **Choices:** a German harbour city is Hamburg, Bremen or Emden, on the North Sea. Königsberg is called Kaliningrad on the map, and the Saar is Saarbrücken. The sixty days of Warsaw end on 31 October 1939. "Lose" and "own" count who holds a province now. Italy is at peace at first and starts with 51 provinces, so it has to take ground for two of its three.
- **Playing on** after a win is possible, and the objectives still open are judged as before. Beating every enemy later shows the end screen again.

**In the state:** `objectives`, for each country with how each one stands; only the player's are judged, every hour. Saves keep version 14. An older save has none and is won by beating every enemy.

**Measured** before upkeep (ADR-048), one game per country on the normal start with a player who does nothing, until 3 September 1940. The Netherlands, France and Poland are beaten on day 148, 220 and 31. Germany reaches one objective, the steel. Britain won on 1 September 1940 without doing anything, as France still stood and nobody lands in Britain. So its third objective is not "lose no British province" but **Belgium still standing on that date**: Belgium fell on day 154 of that game. It counts while Belgium is still neutral, and fails whoever makes it capitulate. If Germany never attacks Belgium, Britain gets it for free.

## ADR-053: Cardboard counters and painted miniatures
**Decision:** zoomed out, divisions are cardboard counters in the owner's colour with the symbols of a staff map. Zoomed in, a painted miniature stands on a round base in that colour, with a paper tag for type, strength and number of divisions (#242). Lars chose this with the staff map (ADR-049). It replaces the flat figures on plates.

- **Our own models:** `game/tools/miniatures.gd` builds them from simple shapes and has Godot render each once. `tools/build_unit_art.py` paints the renders like old table-top miniatures and packs them with the symbols, bases, smoke and fire into `game/data/unit_art.png`. Both are part of `make art`. The game only draws pictures; no 3D runs on the tablet.
- **Four armies** have their own helmets, uniforms, colours and tank: Germany, Poland, France and the United Kingdom. The others borrow the closest helmet: Belgium the French one, Denmark, Ireland and Portugal the British one, the rest the Polish one. Trucks, guns and armoured cars differ in colour, and Germany's armoured car has its aerial frame.
- **`game/data/unit_art.json`** says where each picture is and where each gun ends, so the game and the tool can't disagree.
- **Miniatures grow with the zoom** up to twice their smallest size, and take the room of their base. Those nearer to the viewer cover those behind them, but never a tag. Attackers stand a base away from the defenders.
- **Divisions the player can't make out** (ADR-039) stay a plain paper card with a question mark at every zoom.

**Consequences:**
- The atlas is 1.3 MB in the repo and about 15 MB in the tablet's memory. It isn't compressed for the GPU, which would blur the thin lines.
- On a short road between two provinces there is no room between the bases, so an attacker's miniature is drawn further back than it is. When the battle ends it glides to its place in a moment.
- The panels (#243) still have the old look.
