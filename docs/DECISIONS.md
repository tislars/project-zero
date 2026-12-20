# Decisions

## ADR-001: GDScript and the Compatibility renderer

**Context:** The game targets Android tablets and is built by an agent on a headless server.

**Decision:** Write all game code in GDScript (not C#) and use the Compatibility (OpenGL) renderer.

**Consequences:** No .NET build step and a simple Android and web export. Compatibility runs on more tablets and in the browser, and the map shader (LUT + fragment shader) needs nothing more. No compute shaders.

## ADR-002: Toolchain in Docker

**Context:** gemstone should stay free of project dependencies (Godot, export templates, Android SDK, Python geo libraries).

**Decision:** All tooling runs in the `project-zero-dev` image (`docker/Dockerfile`). Make targets call `docker run` with the host user ID and the repo mounted at `/work`. Godot is pinned to 4.8-stable via `GODOT_VERSION`.

**Consequences:** The host needs only Docker, make and git. Rendering (`make shot`, M0-4) will use Mesa software rendering under Xvfb in the container, the same as on a GPU-less host. Later issues extend the image rather than installing on the host. Upgrading Godot means bumping one build arg and rebuilding.
