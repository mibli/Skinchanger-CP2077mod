# Experimental runtime scope finishes

This branch applies generated custom scope colours to the original scope's
mesh component rather than replacing the scope item. The save-backed
`SCPRuntimeScopeSystem` stores the finish against the scope's full ItemID.
Moving that same scope should carry the finish to another weapon. No custom
item is given to the player by this path.

## Install and test

Build/install the core mod as usual and install the matching optional
CustomScopes pack. Fit an original vanilla scope, then choose Graphite or
Matte Black in the scope picker. Previously swapped SCP scopes should be
restored by the legacy workflow before testing.

1. Check the original scope's item ID and stats before/after selecting a
   finish; they should not change.
2. Check held weapon, holstering, re-equipping, and inventory player preview.
3. Save/reload, including after moving the attachment to another weapon.
4. With a disposable test save, remove the custom pack and reload.
   The scope should still exist and render its original appearance.
5. On another disposable copy, remove the whole mod and reload.
6. Select Default to clear the finish; re-equip the weapon for the original
   model to be rebuilt. Alternatively, with the gun drawn, run
   `GetMod("SkinChangerPlus").scope_transmog_clear()` in CET and re-equip.

## Implementation and limits

- Only generated `scp_custom_*` scope looks use the new path. Other looks,
  weapon skins, attachment upgrades, and temporary picker previews retain
  their existing behavior. Legacy save data is not migrated.
- The module reconciles existing entity assemblies at most four times per
  second while preferences exist. It never keeps native component references
  between passes.
- Housing components are matched by model and numeric assembly suffix;
  ambiguous matches are skipped. Decals and other components are untouched.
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
