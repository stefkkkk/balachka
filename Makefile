-include local.mk
RUN = docker run --rm -u $(shell id -u):$(shell id -g) --network none -v $(CURDIR):/w -w /w -e PYTHONDONTWRITEBYTECODE=1 balachka-tools python

.PHONY: image assets test shots gallery install
image: ; docker build -q -t balachka-tools tools
assets: image ; $(RUN) tools/build_assets.py
test: image ; $(RUN) tools/test_addon.py
shots: image ; $(RUN) tools/shots.py
gallery: image ; $(RUN) tools/gallery.py
install:
	@test -d "$(ADDONS)" || { echo "Set ADDONS to the game's Interface/AddOns folder, here or in local.mk"; exit 1; }
	rm -rf "$(ADDONS)/Balachka" && cp -r Balachka "$(ADDONS)/Balachka" && sed -i "s/@project-version@/$$(git describe --tags --always --dirty)/" "$(ADDONS)/Balachka/Balachka.toc"
