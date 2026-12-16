PYTHON ?= python3
ZIP ?= dist/SkinChangerPlus.zip

CATALOGUE := r6/tweaks/skinchangerplus_record_names.yaml
SOURCES := r6/tweaks/skinchangerplus.yaml \
           r6/tweaks/^skinchangerplus_records.yaml \
           r6/tweaks/^skinchangerplus_records_ep1.yaml \
           r6/tweaks/_skinchangerplus_iconic.yaml \
           r6/tweaks/_skinchangerplus_iconic_ep1.yaml \
           r6/tweaks/_skinchangerplus_secret_looks.yaml

.DEFAULT_GOAL := package
.PHONY: all build catalogue package clean
all build: package

catalogue: $(CATALOGUE)

$(CATALOGUE): tools/generate-skin-name-catalogue.py $(SOURCES)
	$(PYTHON) tools/generate-skin-name-catalogue.py

package: catalogue
	$(PYTHON) tools/package-mod.py "$(ZIP)"

clean:
	rm -f "$(CATALOGUE)" "$(ZIP)"

# Optional local scope pack; regular package builds remain game-independent.
GAME ?=
WOLVENKIT ?= wolvenkit-cli
SCOPE_CONFIG ?= tools/scope-presets.yaml
SCOPE_ZIP ?= dist/SkinChangerPlus-CustomScopes.zip
SCOPE_ARGS ?=
SCOPE_MODELS ?=
SCOPE_REPORT ?= dist/scope-layers.json
SCOPE_MODEL_ARG = $(if $(strip $(SCOPE_MODELS)),--models "$(SCOPE_MODELS)",)

.PHONY: scope-pack scope-inspect scope-test
scope-pack:
	@test -n "$(GAME)" || (echo "Set GAME to your Cyberpunk 2077 directory"; exit 1)
	$(PYTHON) tools/generate-scope-pack.py --game "$(GAME)" --cli "$(WOLVENKIT)" --config "$(SCOPE_CONFIG)" --output "$(SCOPE_ZIP)" $(SCOPE_MODEL_ARG) $(SCOPE_ARGS)

scope-inspect:
	@test -n "$(GAME)" || (echo "Set GAME to your Cyberpunk 2077 directory"; exit 1)
	$(PYTHON) tools/generate-scope-pack.py --game "$(GAME)" --cli "$(WOLVENKIT)" --inspect --report "$(SCOPE_REPORT)" $(SCOPE_MODEL_ARG) $(SCOPE_ARGS)

scope-test:
	$(PYTHON) -m unittest discover -s tools -p 'test_scope_pack.py'
