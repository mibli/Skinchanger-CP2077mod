# Skin Shaker Scopes (SSS)

Optional, locally generated scope-housing materials. Install the Skin Shaker
runtime and this pack; the SCP pack is optional. No legacy REDscript is built
or shipped. New builds use the `Items.SSS_` record namespace, `sss_custom_`
visual tags and `sss_custom_scopes` depot paths. Graphite is no longer generated
by default.

## Build or reuse

Requires Python 3, PyYAML, WolvenKit CLI and your own Cyberpunk game files for
building. Runtime and SCP packaging do not require WolvenKit or PyYAML.

From the repository root, edit `res-packs/sss/scope-presets.yaml` then run:

```sh
make sss-build GAME="/path/to/Cyberpunk 2077"
make sss
# Both steps together:
make scope-pack GAME="/path/to/Cyberpunk 2077"
# Reuse an existing binary pack:
make sss-import SCOPE_SOURCE="/path/to/SkinChangerPlus-CustomScopes.zip"
make sss
```

The build produces `res-packs/sss/build/` with only the install files
(scope archive, ArchiveXL patch, cosmetic YAML and additive manifest).
Packaging creates a date-versioned SSS ZIP with meta.ini. The scope archive
is now `SSS_CustomScopes.archive`, paired with its own ArchiveXL file and
`sss_custom_scopes.yaml`. Update the runtime at the same time and replace the old
SSS installation instead of leaving both copies installed. Old custom preferences
reference the former record IDs and return to the original finish. Legacy
imports rename the archive and record IDs but retain the binary's original
visual tags and depot paths. Do not commit generated resources or cache files.

Customize CLI path with `WOLVENKIT=/path/to/wolvenkit-cli`, configuration with
`SCOPE_CONFIG=/path/to/presets.yaml`, and models with `SCOPE_MODELS=short_01,long_01`.
For pre-exported WolvenKit JSON use `SCOPE_ARGS='--exports /path/to/json'`.
For JSON/config-only debugging use `SCOPE_ARGS='--generate-only /path/to/new-folder'`
with the `sss-build` target (not `scope-pack`). `make scope-test` runs
game-independent generation, import and packaging tests.

Cold-cache builds group extraction by archive and dependency wave, and batch
JSON conversion in groups of up to 48 files across depot directories. If a batch
cannot resolve or produce the expected outputs, the original extraction or
conversion path is used. Each build prints the WolvenKit invocation counts and
elapsed time. Pass `SCOPE_ARGS=--no-batch` to compare with the original path.

The default configuration builds just matte black (`#101010`, roughness 0.85,
metalness 0.15): 16 scope models and 22 cosmetic records including the tier-5
variants. Rebuild to get the darker finish and remove graphite; importing an
old compiled pack preserves its original materials and cosmetic records.

## Inspect materials

```sh
make scope-inspect GAME="/path/to/Cyberpunk 2077" SCOPE_MODELS=short_01
```

Inspection prints zero-based layer indices, opacity, material template,
existing color/roughness/metalness presets, candidate layers and mask paths.
The detailed report is saved to `dist/scope-layers.json` (override
`SCOPE_REPORT`). It does not generate a binary pack.

All 16 models have explicit initial layer selections in the configuration.
Only GimletEye's original mapping was visually verified in the prior work;
test other models in game. Unsupported extraction or material layouts fail
by default. `SCOPE_ARGS=--skip-unsupported` can omit unsupported models,
but their custom records will no longer be present in the rebuilt pack.
Binary conversion and packing still fail closed.

The `materials` map defines reusable color, roughness and metalness; presets
choose a material and their keys form persistent cosmetic IDs. `scope_layers`
selects the layers shared between presets, and `overrides` can refine parameters
or assign materials to individual layer indices. See the bundled config.
Automatic layer selection is a heuristic, not visual mask analysis. Unselected
layers, original masks, glass and auxiliary meshes are unchanged. Keep stable
preset keys if changing colors. SSS uses only native game stock icon records, listed in `scope-icons.json`.
No SCP archive, definitions or assets are included or required. The picker
uses stock thumbnails for now; color-specific thumbnails are not generated.

## Native scope assembly audit (developer)

After a complete SSS build, run `python tools/export-native-scope-recipes.py`
from the repository root to inspect the cached original game scope assemblies.
The audit writes `dist/native-scope-recipe-audit.json` with depot hashes, typed
mesh component fields from both source and compiled definitions, and any
housing appearance references missing from the original mesh. It does not
invoke WolvenKit, install game resources or generate runtime records. If more
than one complete cached fingerprint exists, pass `--cache <fingerprint-dir>`
to choose the appropriate game version.
