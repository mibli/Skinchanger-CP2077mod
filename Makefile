PYTHON ?= python3
WOLVENKIT ?= wolvenkit-cli
SCOPE_ARGS ?=
SCOPE_REPORT ?= dist/scope-layers.json
PACKAGE_ARGS ?=
SSS := res-packs/sss
SCOPE_CONFIG ?= $(SSS)/scope-presets.yaml

.PHONY: package runtime scp sss sss-build sss-import scope-pack scope-inspect scope-test
package:
	$(PYTHON) tools/package.py $(PACKAGE_ARGS)
runtime:
	$(PYTHON) tools/package.py --component runtime $(PACKAGE_ARGS)
scp:
	$(PYTHON) tools/package.py --component scp $(PACKAGE_ARGS)
sss:
	$(PYTHON) tools/package.py --component sss $(PACKAGE_ARGS)
sss-build:
	@test -n "$(GAME)" || (echo 'Set GAME to your Cyberpunk installation'; exit 1)
	$(PYTHON) $(SSS)/generate-scope-pack.py --game "$(GAME)" --cli "$(WOLVENKIT)" --config "$(SCOPE_CONFIG)" $(if $(SCOPE_MODELS),--models "$(SCOPE_MODELS)",) $(SCOPE_ARGS)
sss-import:
	@test -n "$(SCOPE_SOURCE)" || (echo 'Set SCOPE_SOURCE to a compiled custom scope ZIP or install tree'; exit 1)
	$(PYTHON) tools/import-scope-pack.py "$(SCOPE_SOURCE)" --stage
scope-pack: sss-build
	$(PYTHON) tools/package.py --component sss $(PACKAGE_ARGS)
scope-inspect:
	@test -n "$(GAME)" || (echo 'Set GAME to your Cyberpunk installation'; exit 1)
	$(PYTHON) $(SSS)/generate-scope-pack.py --game "$(GAME)" --cli "$(WOLVENKIT)" --inspect --report "$(SCOPE_REPORT)" $(if $(SCOPE_MODELS),--models "$(SCOPE_MODELS)",) $(SCOPE_ARGS)
scope-test:
	$(PYTHON) $(SSS)/test_scope_pack.py
	$(PYTHON) tools/test_export_native_scope_recipes.py
	$(PYTHON) tools/test_import_scope_pack.py
	$(PYTHON) tools/test_package.py
