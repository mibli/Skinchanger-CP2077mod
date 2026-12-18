# Skin Shaker Scopes (SSS)

Optional, locally generated scope-housing materials. Install the Skin Shaker
runtime and this pack; the SCP pack is optional. No legacy REDscript is built
or shipped. Stable cosmetic records and depot paths retain their original
`scp_custom_` names so existing custom looks remain compatible.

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
(archive, ArchiveXL patch, cosmetic YAML and additive manifest).
Packaging creates a date-versioned SSS ZIP with meta.ini. The original
`SCP_CustomScopes.archive` name and resource paths are intentional. Never
install both a legacy and a new generated pack. Do not commit generated
resources or cache files.

Customize CLI path with `WOLVENKIT=/path/to/wolvenkit-cli`, configuration with
`SCOPE_CONFIG=/path/to/presets.yaml`, and models with `SCOPE_MODELS=short_01,long_01`.
For pre-exported WolvenKit JSON use `SCOPE_ARGS='--exports /path/to/json'`.
For JSON/config-only debugging use `SCOPE_ARGS='--generate-only /path/to/new-folder'`
with the `sss-build` target (not `scope-pack`). `make scope-test` runs
game-independent generation, import and packaging tests.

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
preset keys if changing colors. The picker uses the original scope icon where
a shared SCP icon is unavailable; SSS does not generate custom thumbnails.
