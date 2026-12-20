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

**Consequences:** North–south shapes look closer to the familiar atlas map than equirectangular, without Mercator's blow-up of Scandinavia. Miller is defined for the whole world, so M6 can reuse it. Distances and areas are not true, so game rules must use the neighbour graph, not pixel distances.

## ADR-009: Province IDs follow Natural Earth's adm1_code order

**Context:** `provinces.png` encodes one ID per province (R + G×256). Saves, the owner LUT and `provinces.json` all refer to these IDs, so they must not shuffle between runs.

**Decision:** Sort the kept provinces by Natural Earth's `adm1_code` and number them 1..N. ID 0 is sea or no land. The source zip is pinned by checksum (#34), and the PNG is imported lossless, without mipmaps and with 3D detection off, so Godot reads the exact IDs.

**Consequences:** The same data always gives the same IDs. Adding a country, or merging and splitting provinces (#33), renumbers the provinces after it. That is fine before there are saves; once saves exist, a change needs a migration or stable IDs from `overrides.yaml`.
