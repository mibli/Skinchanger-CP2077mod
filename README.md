# Skin Shaker — isolation milestone

Cosmetic-only weapon and scope reconstruction for Cyberpunk 2077. The
original ItemID, original TweakDB record, stats, mods and attachments stay
on the inventory item. The runtime can rebuild the equipped rendering
entity without creating or replacing the owned item.

This branch is a separate project. The working SkinChangerPlus transmog
implementation remains on `skinchanger-transmog`. No migration,
compatibility patch, item-record replacement, bonus stats, extra mod slots,
attachment tier upgrades or legacy uninstall workflow is included.

## Layout / installation

- `runtime/`: install its contents into the game directory.
  CET module: `SkinShaker`; REDscript classes: `SS*`.
  Runtime preferences, reconstructed finish recipes, and debug settings
  are separate from SkinChangerPlus.
- `resource-pack/`: install its contents into the game directory.
  These are the shared appearance-only TweakXL records and archive assets.
  Their existing Items.SCP_ / Items.SCPI_ identifiers, atlas paths and
  ArchiveXL tags remain unchanged; they are used as *preview sources*,
  never as inventory replacements.
- Run `python3 tools/package.py` from the checkout to create two separate
  installable ZIPs in `dist/`.

Requires Cyber Engine Tweaks, REDscript, Codeware, TweakXL and ArchiveXL
(for the look-tag and secret-look patches). Use this branch with its
filtered resource pack. Do not copy the full SkinChangerPlus distribution
into the game alongside it. The optional custom-scope material pack is
still recognised by its original archive name; its standalone distribution
has not yet been verified.

## Native palette and runtime testing

On a backed-up save with vanilla weapons, equip an original weapon in a
weapon slot and open its inventory detail screen. A narrow SKIN tab sits
on the right edge of each supported weapon or scope tile. Click it (or use
the inventory's navigate-right action while targeting that tile) to open
a compact contextual picker. Directional navigation moves the red focus
frame through the grid; blue marks the saved finish. Select/proceed applies
the focused look, and cancel or clicking outside dismisses without a change.
The original-appearance option remains available. The picker has no modal
notification, fade or fullscreen dimming. It closes when its exact owner
changes; selecting a finish refreshes only the matching detail column.
Both tabs use the exact weapon and fitted scope IDs. The runtime rejects stale
selections if either item was replaced while the picker was open.

If a SKIN tab is missing, inspect the live UI diagnostics in the CET console:

```lua
print(Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService")):Diagnostics())
```

This reports the weapon's record name, catalogue option count, and whether
the actual weapon and scope display widgets were found.

The original console commands remain available for testing:

```lua
print(GetMod("SkinShaker").weapon_looks(0))
print(GetMod("SkinShaker").weapon_skin(0, "Items.SCP_Preset_Liberty_Default__dex").message)
print(GetMod("SkinShaker").scope_looks(0))
print(GetMod("SkinShaker").scope_skin(0, "Items.SCP_w_att_scope_short_01__military1").message)
print(GetMod("SkinShaker").weapon_skin(0, "original").message)
```

Use a variant listed for your weapon or scope, not necessarily the example.
Slot numbers are 0–5, and commands reject unsupported or empty slots.
The existing hidden preview resolver needs the inventory detail screen
for cold appearance discovery. Close the inventory and inspect the same
original item. Restore original scope look with `scope_skin(0, "original")`
and redraw if required.

Inventory icons are resolved directly in REDscript from the saved item
preference, at the inventory data construction and UI item icon getter stages.
The original item and the native icon loader are unchanged; missing records or
empty icon paths retain the vanilla result. Reopen inventory to refresh an
existing tile after a console change; the palette explicitly refreshes its
selected detail column. No atlas preloading or full inventory rebuild is added.

The palette uses the existing runtime catalogue. It uses shipped appearance
records, matches their actual model resource and keeps the
separate Arasaka/Boar Carver lines distinct. Iconics use their own pinned
look records. On-demand modded records and legacy inventory records are
not supported; no compatibility or automatic migration is attempted.

Diagnostics:
```lua
print(GetMod("SkinShaker").debug_mode(true, "resolver", "assembly", "refresh"))
print(GetMod("SkinShaker").weapon_reconstruction_debug())
print(GetMod("SkinShaker").weapon_saved_finish_status())
```

## Verification

Run the Lua regression tests with Lua 5.4 from the checkout root:
```sh
for f in tools/test_*.lua; do lua "$f" || exit; done
```

No native compiler or game installation is available in this environment.
Native compilation, button placement/clipping, pointer and controller input,
popup open/close behaviour, live catalogue coverage, instant redraw, cold save
recovery, and loading after removal need game-side testing. The initial palette
does not include per-finish swatch tints or legacy extra buttons.
