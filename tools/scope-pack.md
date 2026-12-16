# Optional custom scope pack

Requires Python 3, PyYAML (install through your package manager or a virtual
environment), a working WolvenKit CLI, and your own Cyberpunk game files.
The regular mod build and release ZIP do not require any of these additions.

Edit `tools/scope-presets.yaml` and run from the repository root:

```sh
make scope-pack GAME="/mdata/SteamLibrary/steamapps/common/Cyberpunk 2077"
```

Override the CLI with `WOLVENKIT=/path/to/wolvenkit-cli`, configuration with
`SCOPE_CONFIG=/path/to/presets.yaml`, and output with `SCOPE_ZIP=...`.
If using pre-exported WolvenKit JSON, pass
`SCOPE_ARGS='--exports /path/to/json'`.
Run `make scope-test` for game-independent tests. For debugging, add
`SCOPE_ARGS='--generate-only /path/to/new-debug-folder'`.

The build extracts the necessary resources by depot hash from the local game,
caches JSON in the ignored `.scope-cache/` directory, and produces
`dist/SkinChangerPlus-CustomScopes.zip`. Install that separately after the
matching SkinChangerPlus revision, with higher file priority in your mod
manager. It replaces only the generated scope catalogue in the base mod;
the game resources themselves are extended via ArchiveXL. Remove the older
private GimletEye prototype and switch custom scopes back to a vanilla look
before removing/renaming a preset or uninstalling its pack. Keep stable preset
IDs (the YAML keys) when adjusting colours. One combined custom pack at a time.

## Generate and inspect other scopes

GimletEye (`short_01`) is the default, with its tested explicit layer list.
Build more scope models without editing your configuration:

```sh
make scope-pack GAME="/path/to/Cyberpunk 2077" SCOPE_MODELS=all
# Or choose only some:
make scope-pack GAME="/path/to/Cyberpunk 2077" SCOPE_MODELS=short_01,long_01
```

The other models have not yet been validated in-game. Unsupported extraction
or material layouts fail by default. To generate only the models that pass
the JSON generation stage, add `SCOPE_ARGS=--skip-unsupported`. Read the
printed skipped-model list: do not replace a pack that contains custom
records currently in your save if the new pack omits them. Binary conversion
and packing still fail closed. Tier-five records use the original tier-five
base where available. Custom finishes use a text picker tile and vanilla
inventory icon where one exists.

To discover the correct layer numbers before building any pack:

```sh
make scope-inspect GAME="/path/to/Cyberpunk 2077"
# Inspect one or several models:
make scope-inspect GAME="/path/to/Cyberpunk 2077" SCOPE_MODELS=short_01
```

This uses the same cache and housing discovery as the builder, and prints
zero-based layer indices, opacity, material template filenames, existing
color/roughness/metalness presets, candidate layers, plus the first- and
third-person mask paths. The detailed report is saved to
`dist/scope-layers.json` (override with `SCOPE_REPORT=...`). A failing
model is recorded as an error while inspection continues for the others.
No binary pack is generated. The inspector does not require PyYAML.

The automatic choice (`layers: auto`, the default for unconfigured models)
selects nearly opaque plastic and metal layers with no combined overrides.
It is a heuristic, not visual mask analysis. In particular it may miss a
painted or translucent layer, or select a plastic detail. Use an explicit
array to override it. The GimletEye config selects layers 0–6, 10–12, 17
and 18, verified visually in the previous test.

For precise identification, take the reported mask path into WolvenKit
and export its individual mask images as described in the
[MLMask/MLSetup guide](https://wiki.redmodding.org/wolvenkit/wolvenkit-app/usage/import-export/import-export-mlmask-and-mlsetup).
Inspect the numbered masks to see which areas they cover. Another option
is to test a deliberately bright color with a single selected layer, then
restore your preferred color. For example:

```yaml
overrides:
  short_01:
    graphite:
      color: "#FF00FF"
      layers: [1]
```

Color is a normalized RGB material multiplier, not a guaranteed on-screen
hex color; lighting and existing textures still affect it. Roughness and
metalness set the template's output-level bias with zero scale. All edits
modify existing named presets inside private template copies; unselected
layers, original masks, glass and auxiliary meshes are unchanged.

No third-party recolour assets are required or included.

Never commit the cache, debug exports, or generated game resources.
