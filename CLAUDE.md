# CLAUDE.md – Project Zero

Project Zero (working title) is an offline single-player WW2 strategy game for Android tablets. It is built in Godot 4 with GDScript, in the style of Call of War / Supremacy 1942. Read `docs/PLAN.md` for the architecture and milestones. Decisions are recorded in `docs/DECISIONS.md`.

## Context

- You run on a home server (gemstone). Lars drives you from an Android tablet over SSH and tmux, often while travelling.
- Lars can only see the game on the tablet. Always deliver something he can look at: a screenshot (`make shot`), a web build (`make web`) or an APK (`make apk`).
- Keep messages short. Lars reads them on a tablet screen.

## Working rules

1. One issue per branch: `feat/<nr>-short-name` or `fix/<nr>-short-name`.
2. In `game/sim/` and `tools/`, work test-first: write a failing test, then the code.
3. Run `make test` before every commit. For view work, also run `make shot`, look at the screenshot yourself and add it to the PR: commit it to the orphan `shots` branch as `pr-<nr>/<name>.png` and link `https://github.com/tislars/project-zero/blob/shots/pr-<nr>/<name>.png?raw=true`.
4. Open a PR with `Closes #<nr>`, a short description, the screenshot, and tablet test steps (what to tap, what should happen).
5. After opening or updating a PR, run the `reviewer` subagent on it and fix what it finds.
6. Merge your own PR with `gh pr merge --squash --delete-branch` once `make test` passes and the reviewer says **Ready to merge**. Never bypass checks. Leave the merge to Lars when the PR asks him a question (rule 10) or changes how the game looks or feels: say so in the PR and move on to the next issue.
7. Stay within the issue's scope. If you spot something else, open a new issue with `gh issue create`.
8. Keep the host clean: run all tooling (Godot, Python, Android SDK) in the Docker image via the Makefile. Add dependencies to `docker/Dockerfile`, never to the host. See ADR-002.
9. Record any decision with consequences as a short ADR in `docs/DECISIONS.md`.
10. If something affects the game's feel or style and you are unsure, ask in the PR or issue rather than guessing.
11. Keep going without being asked. When a PR is merged or waits on Lars, pick up the next open issue: lowest milestone first, then lowest number. Skip issues that touch the same files as, or need the output of, a PR still waiting for Lars. When a milestone's issues are all closed, stop until Lars closes the GitHub milestone: that is his sign that the gate (PLAN §7) passed on the tablet.

## Conventions

- Everything is in English: code, identifiers, commits, file names, issues, PRs and docs.
- GDScript with static types (`var x: int`), one class per file, `class_name` where useful.
- `game/sim/` contains no nodes and no scenes, only `RefCounted` classes. The simulation is deterministic given a fixed seed.
- The view (`game/view/`, `game/ui/`) reads the state and reacts to events. It contains no game rules.
- Province IDs: ID = R + G×256 in `provinces.png`. Lossless PNG, with filtering and mipmaps off.
- Map data: ship only public domain data, Natural Earth and NOAA's ETOPO 2022 (ADR-049). Use GPL sources for reference only.
- Project name: the display name lives only in `project.godot` and the export presets, so it is easy to change later.
- Performance and size: the game must run smoothly on a mid-range tablet, and the APK must stay well under 500 MB. Prefer work at build time (`tools/`) over work at runtime, and mention in the PR when a change adds noticeably to the APK size or frame time.

## Commands

| Command | Does |
| --- | --- |
| `make image` | Builds the `project-zero-dev` Docker image with the toolchain |
| `make check` | Opens the Godot project headless and quits |
| `make map` | Runs `tools/build_map.py` and produces `game/data/provinces.png`, `provinces.json`, `ground.webp` and `out/preview.png` |
| `make art` | Renders the miniatures, draws the unit and battle sprites into `game/data/unit_art.png` and `.json` and the app icon into `game/icon/` |
| `make test` | pytest (tools) and GUT headless (game) |
| `make balance` | Plays the Netherlands against Belgium and Germany against Poland headless, planned attack against brute force, in about a minute |
| `make simulate` | Plays 24 full games headless, checks the rules every hour and prints a balance table, in about 6 minutes; `ARGS="--player=NLD --seed=3 --days=60"` for a part |
| `make shot` | Screenshot of the main scene under Xvfb to `out/shot.png`; `SCENE=res://...` for another scene |
| `make web` | Web export to `out/web/`, served on the tailnet at `https://gemstone.tail5a1e12.ts.net/project-zero/` (docs/SETUP.md) |
| `make apk` | Debug APK to `out/project-zero.apk` |

If a command doesn't exist yet, it belongs to issues M0-1 to M0-5.
