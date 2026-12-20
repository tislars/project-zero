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
