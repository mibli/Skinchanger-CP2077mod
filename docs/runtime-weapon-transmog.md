# Experimental runtime weapon finishes

The weapon picker on this branch never silently falls back to inventory
replacement. Conventional default, military, neon and pimp finishes are supported on
recognized original firearm families. Other cosmetic catalogue looks are
accepted only if an assembled mesh declares the requested appearance.
Crafted and legacy replacement records, geometry-changing iconic looks,
and unsupported mesh appearances are rejected rather than swapped.

## Design

- Save-backed preferences keyed by the original full weapon ItemID, separate
  from scope preferences.
- Ownership is derived from the weapon's actual internal part record families.
  The shared manufacturer/model token is used even if an item record and its
  rendered mesh use different weapon class prefixes (e.g. submachinegun/smg).
  Scope and muzzle components are not part of this selection.
- The native picker catalogue authorizes variants. A nonstandard appearance
  must be found on a drawn or matching preview assembly before it is saved;
  retry after resource loading if prompted. Catalogue names may differ from
  actual mesh names. Family-scoped aliases map catalogue looks to mesh tags
  while retaining the catalogue choice for saves, icons and history.
  Shigure's clean `shigure_default` maps to `default`, and worn
  `shigure_2077` maps to `old`, on Saratoga meshes declaring both tags.
  This mapping is based on the in-game mesh dump and the existing catalogue
  comments; visual parity with the legacy entity appearance still needs
  in-game confirmation. Grad's `soviet` is a native mesh tag.
- Codeware loads each candidate mesh resource asynchronously using its existing
  hash. Only appearances actually declared by that mesh can be applied.
- The bounded cache retains the names, not the native resources or components.
  Pending resource tokens are released after completion.
- The held weapon and matching inventory puppet copy are reconciled at most
  four times per second. Tile icons use the selected variant's existing icon.
- Apply and runtime undo/redo never call the legacy swap engine. Restoring
  the original preference (or running the clear command) requires re-equipping
  to rebuild the original assembly. No forced re-equip is performed.

## Test plan

1. Fit a vanilla Nue with a scope and silencer. Take a backup save.
2. Select Pimp 1, Neon 2, Military 1 and Default. Check the original ItemID,
   attachment IDs and stats. No loot messages should appear.
3. Re-equip and save/reload; check the weapon and scope appearances separately.
4. Test switching and inventory preview. Check Undo / Redo.
   Repeat on Grad (standard looks and Soviet) and Shigure (special looks).
   Rejection of an unsupported tag must not change the stored preference.
5. On a disposable copy, remove the mod and reload. The original gun and
   attachment items should remain; native appearances should return.

To clear the preference without giving or replacing any item, run CET with
the weapon drawn: `GetMod("SkinChangerPlus").weapon_transmog_clear()` and
re-equip.

## Limitations

This spike only changes compatible existing mesh appearances; it does not
replace parts, alter chunk masks, or reproduce special geometry. Decal and
other component differences not represented by mesh appearance tags are not
yet handled. The Nue body and Codeware resource inspection were verified in
CET; full weapon application, other weapon families, persistence, and
uninstallation of weapon preferences need in-game testing. Custom Weapon
Colours interaction, non-held preview mapping, stash/vendor icons and legacy
migration remain separate work. Do not mix the two paint systems during tests.

Game-free tests: `lua tools/test_weapon_transmog.lua` and
`lua tools/test_scope_transmog.lua`.
