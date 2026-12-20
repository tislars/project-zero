# Setup

Everything runs in Docker (ADR-002). The host needs only Docker, make, git and Tailscale.

## Toolchain image

`make image` builds `project-zero-dev` from `docker/Dockerfile`. It contains:

- Godot 4.8 and its Android export templates, both checked against the release's `SHA512-SUMS.txt`
- OpenJDK 17
- Android command-line tools, `platform-tools`, `build-tools;36.1.0` and `platforms;android-36`

Every `make` target builds the image first, so after a reinstall `make apk` is enough. The first build takes a few minutes.

## Android debug APK

`make apk` writes `out/project-zero.apk` (arm64, debug-signed) and verifies the signature.

- The debug keystore lives in the Docker volume `project-zero-keys` and is created on the first `make apk`. Don't delete the volume: a new key means Android refuses to update the installed app until you uninstall it.
- Godot finds the SDK and JDK through `ANDROID_HOME` and `JAVA_HOME` in the image, and the keystore through `GODOT_ANDROID_KEYSTORE_DEBUG_*` in the Makefile. No editor settings and no secrets are in the repo (ADR-005).

## Install on the tablet

With the tablet on the tailnet:

```sh
tailscale file cp out/project-zero.apk xiaomi-pad-7:
```

On the tablet, open the Taildrop notification (or the Downloads folder), tap the APK and allow installs from that app if Android asks.

## Web build on the tailnet

`make web` exports to `out/web/`. The export has thread support off, so it needs no `Cross-Origin-Opener-Policy` / `Cross-Origin-Embedder-Policy` headers and any static file server works (ADR-007).

Serve it once, tailnet-only (no Funnel). This survives reboots and keeps serving whatever `make web` last wrote:

```sh
sudo tailscale serve --bg --https=443 --set-path=/project-zero ~/dev/project-zero/out/web
```

Then open `https://gemstone.tail5a1e12.ts.net/project-zero/` on the tablet. Don't add `--funnel`: that makes it public. Port 8443 already has a public Funnel for something else; leave it alone. To stop: `sudo tailscale serve --https=443 --set-path=/project-zero off`.
