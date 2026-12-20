IMAGE := project-zero-dev
DOCKER := docker run --rm -u $(shell id -u):$(shell id -g) -v $(CURDIR):/work
RUN := $(DOCKER) $(IMAGE)
KEYS_VOLUME := project-zero-keys
DEBUG_KEYSTORE := -v $(KEYS_VOLUME):/keys:ro \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_PATH=/keys/debug.keystore \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_USER=androiddebugkey \
	-e GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android
GODOT := $(RUN) godot --headless --path game

.PHONY: help image check map test shot web apk

help: ## List targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

image: ## Build the Docker toolchain image
	docker build -t $(IMAGE) docker

check: image ## Open the Godot project headless and quit
	$(GODOT) --quit

map: ## Build provinces.png, provinces.json and out/preview.png (M1)

test: image ## Run pytest (tools/) and GUT headless (game/tests/)
	$(RUN) sh -c 'pytest -q tools; status=$$?; [ $$status -eq 0 ] || [ $$status -eq 5 ]'
	$(GODOT) --import
	@mkdir -p out
	@# GUT skips test scripts that fail to parse and still reports success, so fail on any script error.
	@$(GODOT) -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit > out/gut.log 2>&1; \
		status=$$?; cat out/gut.log; [ $$status -eq 0 ] && ! grep -q 'SCRIPT ERROR' out/gut.log

shot: ## Screenshot of the main scene to out/shot.png (M0-4)

web: ## Web export to out/web/ (M0-5)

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
