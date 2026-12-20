IMAGE := project-zero-dev
RUN := docker run --rm -u $(shell id -u):$(shell id -g) -v $(CURDIR):/work $(IMAGE)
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

apk: ## Debug APK to out/project-zero.apk (M0-3)
