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

The first default is GimletEye, `short_01`, whose additive appearance
mechanism was tested in-game. Other models can be selected individually or
with `models: all`; their resource layouts and the new procedural finish
are not yet game-tested. Unsupported layouts fail instead of silently
producing incomplete packs. Tier-five records use the original tier-five
base where available. Custom finishes use a text picker tile and vanilla
inventory icon where one exists.

Color is a normalized RGB material multiplier, not a guaranteed on-screen
hex color; lighting and existing textures still affect it. Roughness and
metalness set the template's output-level bias with zero scale. Default
`layers: [0]` edits the first housing material layer, leaving other layers,
masks, glass and auxiliary meshes unchanged. Per-model/preset overrides can
select other housing layers by zero-based indices. The GimletEye config selects layers 0–6, 10–12, 17 and 18 based on the vanilla
material list; glass, dirt and other detail layers remain unchanged.
The generator edits existing named presets in private template copies.
Inspect the exported setup before editing selections; some layers may
represent logos or other details.
No third-party recolour assets are required or included.

Never commit the cache, debug exports, or generated game resources.
