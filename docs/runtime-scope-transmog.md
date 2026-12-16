# Experimental runtime scope finishes

This branch applies vanilla and generated custom scope colours to the original scope's
mesh component rather than replacing the scope item. The save-backed
`SCPRuntimeScopeSystem` stores the finish against the scope's full ItemID.
Moving that same scope should carry the finish to another weapon. No custom
item is given to the player by this path.

## Install and test

Build/install the core mod as usual. The optional CustomScopes pack is only
required for generated custom colours. Fit an original vanilla scope, then
choose Military, Neon, Default, Graphite or Matte Black in the scope picker. Previously swapped SCP scopes should be
restored by the legacy workflow before testing.

1. Cycle between stock and custom finishes. Check the original scope's item ID
   and stats: they should never change, and Apply should not trigger loot messages.
2. Check held weapon, holstering, re-equipping, and inventory player preview.
3. Save/reload, including after moving the attachment to another weapon.
4. With a disposable test save, remove the custom pack and reload.
   The scope should still exist and render its original appearance.
5. On another disposable copy, remove the whole mod and reload.
6. Select Default to apply the model's default finish without a swap. To discard
   the preference entirely and restore the original item's native appearance
   (which may differ from Default), draw the gun and run
   `GetMod("SkinChangerPlus").scope_transmog_clear()` in CET and re-equip.

## Implementation and limits

- All scope Apply commands use runtime transmog exclusively. Unsupported
  requests fail closed; an old SCP scope needs restoration using the legacy
  branch before applying runtime finishes. Weapon skins, attachment upgrades,
  and explicit temporary picker previews retain their legacy behavior.
  Legacy save data is not migrated.
- The module reconciles existing entity assemblies at most four times per
  second while preferences exist. It never keeps native component references
  between passes.
- Housing components are matched by their canonical mesh resource hashes, not
  component names. All components referencing the same housing are updated;
  decals and other meshes are untouched. The hashes are based on the canonical
  paths used by the scope generator (base game and DLC). Noncanonical housing
  paths are skipped; in-game verification is still needed for each model.
- The inventory puppet is supported; preview IDs are mapped only when the
  preview ID matches the held gun through the game's own helper. The separate
  item/clothing preview is not covered yet.
- Icons are replaced at the inventory tile only if the generated record
  provides an icon. The current generator reuses the stock icon.
- Missing records/archives are ignored. Save/load, full uninstall, and all
  scope models need in-game verification before this is a release feature.

Run the game-free mocked Lua tests with:
```sh
lua tools/test_scope_transmog.lua
```
