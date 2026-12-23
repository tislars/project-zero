IMAGE := project-zero-dev
DOCKER := docker run --rm -u $(shell id -u):$(shell id -g) -v $(CURDIR):/work
RUN := $(DOCKER) $(IMAGE)
KEYS_VOLUME := project-zero-keys
DEBUG_KEYSTORE := -v $(KEYS_VOLUME):/keys:ro \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_PATH=/keys/debug.keystore \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_USER=androiddebugkey \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android
GODOT := $(RUN) godot --headless --path game
SCENE ?= res://main.tscn
SHOT_TIMEOUT := 60

.PHONY: help image check map art test balance simulate shot web apk

help: ## List targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

image: ## Build the Docker toolchain image
	docker build -t $(IMAGE) --build-context tools=tools docker

check: image ## Open the Godot project headless and quit
	$(GODOT) --quit

map: image ## Build the map data from Natural Earth and ETOPO 2022
	$(RUN) python3 tools/build_map.py

art: image ## Draw the unit and battle sprites and the app icon
	$(GODOT) --import
	$(RUN) timeout $(SHOT_TIMEOUT) xvfb-run -a godot --path game --rendering-driver opengl3 --audio-driver Dummy -s res://tools/miniatures.gd
	$(RUN) python3 tools/build_unit_art.py
	$(RUN) python3 tools/build_icon.py

test: image ## Run pytest (tools/) and GUT headless (game/tests/)
	$(RUN) pytest -q -p no:cacheprovider tools
	$(GODOT) --import
	@mkdir -p out
	@# GUT skips test scripts that fail to parse and still reports success, so fail on any script error.
	@$(GODOT) -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit > out/gut.log 2>&1; \
		status=$$?; cat out/gut.log; [ $$status -eq 0 ] && ! grep -q 'SCRIPT ERROR' out/gut.log

balance: image ## Play NLD against BEL headless: planned attack against brute force (ARGS=--seeds=2)
	$(GODOT) --import
	$(GODOT) -s res://tools/campaign.gd -- $(ARGS)

simulate: image ## Play 24 full games headless and check the rules every hour (ARGS="--player=NLD --seed=3 --days=60")
	$(GODOT) --import
	@mkdir -p out && rm -f out/simulate-*.log
	@$(RUN) sh -c 'seq 20 | xargs -P 2 -I {} sh -c "godot --headless --path game -s res://tools/simulate.gd -- $(ARGS) --part={} > out/simulate-{}.log 2>&1"; status=$$?; \
		grep -h "^|" out/simulate-*.log | LC_ALL=C sort -u; ! grep -hv "^|\|^Godot Engine\|^$$" out/simulate-*.log && exit $$status'

shot: image ## Screenshot to out/shot.png (SCENE=res://... for another scene)
	@mkdir -p out && rm -f out/shot.png
	$(GODOT) --import
	$(RUN) timeout $(SHOT_TIMEOUT) xvfb-run -a -s "-screen 0 1280x800x24" \
		godot --path game --rendering-driver opengl3 --audio-driver Dummy -s res://tools/screenshot.gd -- --scene=$(SCENE)
	$(RUN) python3 -c "import struct; w, h = struct.unpack('>II', open('out/shot.png', 'rb').read()[16:24]); print(f'out/shot.png {w}x{h}'); assert w >= 1280 and h >= 800"

web: image ## Web export to out/web/
	@rm -rf out/web && mkdir -p out/web
	$(GODOT) --import
	$(GODOT) --export-debug Web ../out/web/index.html
	@test -s out/web/index.html && test -s out/web/index.wasm

apk: image ## Debug APK to out/project-zero.apk
	@mkdir -p out
	@# The keystore lives in a volume so rebuilding the image keeps the signing key and the tablet accepts updates.
	@docker run --rm -v $(KEYS_VOLUME):/keys $(IMAGE) sh -c '[ -f /keys/debug.keystore ] || { \
		keytool -genkeypair -keystore /keys/debug.keystore -storepass android -keypass android \
			-alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" \
		&& chmod a+r /keys/debug.keystore; }'
	$(GODOT) --import
	$(DOCKER) $(DEBUG_KEYSTORE) $(IMAGE) godot --headless --path game --export-debug Android ../out/project-zero.apk
	$(RUN) sh -c '$$ANDROID_HOME/build-tools/*/apksigner verify out/project-zero.apk'
