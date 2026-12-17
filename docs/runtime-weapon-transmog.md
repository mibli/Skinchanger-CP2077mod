# Experimental runtime weapon finishes

The picker never silently falls back to inventory replacement. A cosmetic
catalogue variant is saved against the original full weapon ItemID, separate
from scope preferences. The native picker still determines allowed variants.
Unrecognized crafted records are not supported by this backend; recognized legacy records can be repainted without migration.

## Dynamic appearance resolver

- The engine assembles a synthetic variant ID in a private, nonblocking item
  preview, with the root hidden and its camera disabled. Opacity and visibility are reinforced during assembly. No inventory
  transaction is needed and the user's gun need not be equipped or drawn.
- Component names, mesh resource hashes and actual appearance tags are read
  from the assembled variant. Two consecutive matching snapshots are required.
  Duplicate components with conflicting appearances are excluded.
- There are no per-weapon family or skin-tag aliases. Scope/muzzle attachments
  and the preview proxy mesh are excluded. Application requires an exact name
  and resource hash match, and the target appearance must exist in the mesh.
- A bounded session cache retains up to 128 variant maps. REDscript does not support persistent String arrays; weapon preferences remain save-backed. Runtime mesh
  resources are loaded asynchronously; only appearance names are cached.
  A saved preference with no cached map needs one inventory visit to resolve.
- The worker serializes jobs, times out after three seconds, disarms the
  entity probe, follows the preview's normal cancel callback (null payload), then releases all native handles and collects Lua garbage before waiting for notification closure.
  If notification uninitialization is not observed, further jobs are blocked
  for the current session.
- The preview closure is not yet verified in-game. This test build deliberately
  leaves the worker disabled until explicitly enabled in CET:
  `GetMod("SkinChangerPlus").weapon_resolver_enable(true)`.
  To stop it: `GetMod("SkinChangerPlus").weapon_resolver_enable(false)`.
  Restarting the game resets this opt-in.
- The held weapon and matching inventory puppet copy are reconciled at most
  four times per second. The icon path is updated but visible Shigure icon
  changes remain unverified.

## In-game test plan

1. Back up the save; enable the experimental resolver in CET.
2. Select a skin on an undrawn Shigure. Look for "resolved" in CET. Close the
   inventory, open a normal preview, and check gameplay input/camera. If the
   notification remains open, press Escape and disable the worker.
3. Draw the gun and compare the selected look, inventory ID, attachment IDs,
   stats and scope case. Repeat for Grad, Nue, and other catalogue weapons.
4. Save/reload, re-equip and check Undo/Redo. Within a session, cached preferences should apply without reopening the inventory; after a full restart the maps must be learned again.
5. On a disposable save copy, uninstall the mod and reload. The original gun
   and attachments should remain; native appearances should return.

To clear the preference without giving or replacing any item, run CET with
the weapon drawn: `GetMod("SkinChangerPlus").weapon_transmog_clear()` and
re-equip.

## Limits

This approach only changes existing compatible mesh appearances, not geometry,
chunk masks or decal differences outside the appearance tags. The catalogue
still needs to expose a modded weapon's variants; the resolver itself needs no
per-model mapping. Session maps are rebuilt after a restart; each target is checked against the current mesh. In-game verification of the full implementation and redscript compilation
is still required. Avoid mixing this with other runtime paint systems during
testing.

Game-free tests: `lua tools/test_weapon_transmog.lua`,
`lua tools/test_weapon_appearance_resolver.lua` and
`lua tools/test_scope_transmog.lua`.

## Experimental geometry dry run

The extraction callback exposes individual appearance data but not a usable
weapon-instance ID. The normal transmog path therefore remains appearance-only.
An explicit geometry test uses session-only target descriptors and proposes
mesh resource changes based on common component names, mutually unique name
stems and unambiguous same-namespace decal/mesh roles. This uses a generic
naming convention, not a weapon-specific table; ambiguous matches and
unmatched components are skipped. It does not change bindings or add components.

After resolving a finish and drawing the original weapon:
- `GetMod("SkinChangerPlus").weapon_geometry_test(false)` lists candidates.
- `GetMod("SkinChangerPlus").weapon_geometry_test(true)` applies candidates.
- `GetMod("SkinChangerPlus").weapon_geometry_restore()` restores the currently
  drawn assembly's changed resources; re-equipping also rebuilds the original.

Use a disposable save. This experiment is not automatically reapplied after
drawing another weapon or selecting another skin. It may show geometry in an
incorrect binding or omit extra decals. The native resource-change API is
proven on a single Grad muzzle mesh; the automated planner is not yet verified
in game.

## Automatic geometry opt-in

`GetMod("SkinChangerPlus").weapon_geometry_enable(true)` enables the native
preview resolver and automatic geometry reconciliation for this game session.
The normal appearance-only path remains the default. Changes are tracked by
full item key and entity ID (no retained component handles). The reconciler
waits for two stable component snapshots, restores previous resource changes
before applying a new finish, and re-applies after a native assembly rebuild.
It supports the held weapon and the existing exact-item inventory-puppet
matching path. No new preview mapping is introduced.

`GetMod("SkinChangerPlus").weapon_geometry_enable(false)` disables automatic
geometry and restores tracked assemblies as they become available. Explicit
`weapon_geometry_restore()` also disables automatic geometry. Restore may
require re-equipping if the native entity is no longer available.
Known scope/muzzle attachment mesh names and binding names are excluded.
Integrated cosmetic silencers do not change functional attachment slots,
ballistics or audio; an attached actual silencer can visibly overlap. This
is intentionally not a gameplay change. Additional target-only components
remain unsupported. Generic name/role matching is heuristic and may skip
modded components or produce mismatched geometry; use a test save.

Planner and automatic lifecycle mocked tests pass. The original two Grad
resource replacements and manual restoration were verified in game; automatic
switching, reload/uninstall and inventory-puppet rendering need verification.

## Legacy source compatibility and diagnostics

Existing recognized SCP/SCPI weapon records may now receive runtime finish
preferences, using the original catalogue family for authorization. This does
not migrate or replace old inventory records: legacy weapons still have their
pre-existing uninstall dependency. Reset clears the runtime preference back
to the source record. SCPI target records are recognized by the same native
catalogue check. `weapon_transmog_debug()` prints the actual drawn item key,
selected variant, exact matching meshes and declared appearance support, plus
unmatched source/target mesh keys.

## Experimental generic additional decals

The synthetic Liberty preview test confirmed an added skinned decal survives
reassembly, but its clone has a zero mesh hash. Loading the original source
hash into the attached clone via ChangeResource renders the missing DEX logo.
No per-weapon resource override is needed.

An explicit test mode learns clone prototypes from the native variant preview
and keeps their original resource hashes/appearance names from the existing
geometry snapshot. It uses the geometry planner's unmatched targets, limits
addition to same-namespace decals with a loaded source prototype, and avoids
adding an already present resource hash. The native bridge is scoped to one
exact inventory ItemID and requires its saved preference to match the armed
variant. Up to eight decals and eight reassembly passes per entity are allowed.
Clones are session-only. The first automatic load is deferred until two
stable polls after attachment, and only a unique empty-resource clone is loaded.

- On a disposable save, enable with `GetMod("SkinChangerPlus").weapon_decals_enable(true)`.
- Resolve a desired finish in the weapon modification screen after enabling
  capture. Draw the intended gun.
- `weapon_decals_test(false)` lists missing decal candidates;
  `weapon_decals_test(true)` arms them for the next reassembly.
- Holster/redraw or unequip/re-equip. Check for "Decals: loaded".
- `weapon_decals_clear()` disarms and hides loaded decals on the current
  matching weapon; re-equip to fully restore the assembly. Disabling decal
  capture also disarms. The normal skin and geometry switches remain separate.

This is an experimental gameplay test, not yet automatic for all selected
items or inventory previews. Extra source decals are not hidden yet; overlap
can occur. The first-person injected clone/animation and save/reload behavior
remain unverified. Only the original runtime preference is persisted; there
are no inventory transactions or persistent injected components.

### Automatic preparation on selection (experimental)

While decal capture is enabled, selecting a variant queues its original exact
inventory ItemID for decal preparation. Once target prototypes and a stable
matching live or inventory-character source assembly are available, the plan
arms before leaving the menu when possible. The held and matching attached
inventory-preview assemblies are reconciled independently. The native bridge
still requires the exact record and combined inventory instance hash; no
forced equipment or attachment changes occur. A cached existing component can
be re-enabled after Clear. This still supports only one active decal plan at
a time and cannot guarantee new geometry on a previously cached gameplay
entity until the engine actually reassembles it. A weapon with no matching
source assembly is deferred until one becomes available.
