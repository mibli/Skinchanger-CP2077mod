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

Equip an original weapon in a weapon slot and open its inventory detail
screen. A narrow SKIN tab sits beside supported weapon and scope tiles in
a separate inventory overlay. Cached live tile coordinates are sampled
on CET updates, including after the native slide-in animation; while the
geometry is moving the tab is faded out and noninteractive. After the
geometry settles for 90 ms the tab fades in over 90 ms. The outline alone
changes on hover. A configured finish uses the subdued teal tab background
and border; the original appearance retains the normal red styling.

Click a tab, press **V**, or click the **right stick (R3)** while the
mouse or virtual cursor focuses the actual equipped weapon/attachment tile
or its SKIN tab. These are the default contextual hotkeys. The hint uses a
native ButtonHintListItem and its raw-key input display; the glyph is updated
only when switching between keyboard and gamepad. Native hint refreshes may
remove the row; only a missing row is recreated. Transient hover-out events
do not clear focus; focusing another item, changing the targeted item identity
or leaving the detail screen does. Both hotkeys use the same validated item
identity. The pad's sort/sell-junk actions are intercepted only in this detail
screen during eligible focus, the modal, or its short R3 guard. No Input Loader
dependency is needed. Configurable keys are planned.
The titleless compact picker uses the SKIN tab's left edge and equipped tile's top edge as its anchor, centers when
space is limited, and does not dim the inventory. It preserves native notification
scaling and validates the actual drawn tile bounds in the panel's parent coordinate space for alignment and height scaling (falling back to the original layout model when transforms disagree) (313 x 98 weapon
and 96 x 98 scope cells at the 1080p reference). The full grid is built once on opening in bounded batches, with a persistent atlas-backed image for each finish. A native clipped scroll area and slider provide smooth scrolling; wheel and arrow navigation request a smooth row offset. Images fade in as their initial layout settles, and neither scrolling nor focus reloads an atlas. The modal releases its item grid and controllers on dismissal; only the noninteractive decorative frame canvas is retained, keyed by its dimensions, for reuse within the detail screen. The first reveal warms the native shapes for 100 ms; cached chrome uses 40 ms. Once geometry and the widget grid are assembled, the opaque chrome is revealed immediately; individual atlas images continue fading in without delaying the window.
the Close control is right aligned beside the shared caption inside the opaque, native vector-beveled picker body. It has a frame only on hover. The applied or focused
finish name is shown in a shared caption below the grid. The vanilla hint rows are temporarily hidden while the picker is open, replaced by native Apply / Back action hints inside the native hint holder. If native hint creation fails, the original rows remain intact. The action glyphs follow the game's current input device. It retains Codeware's
modal notification input ownership: ordinary inventory arrow navigation is
untouched outside the picker, and press, hold, repeat, and release are
consumed while it is open. Arrow keys move focus on press, Enter confirms,
C or Esc cancels, and clicking outside dismisses the picker. Closing hides the opaque panel immediately while retaining the native notification and its input shield for at least 60 ms. The modal then waits for a short quiet interval and key releases (bounded to 750 ms), completes the Codeware detach/hidden callbacks on the update loop, and guards late native navigation and confirm/cancel events for 350 ms. Fresh physical presses cancel the relevant guard. Pressing V or R3 during the close transition queues reopening the same validated item after native teardown. The first request opens without private reflection; after the first native attach, subsequent requests wait for the observed notification parent to leave the actual native children list and for the child count to return to its baseline for at least 50 ms. If that does not happen within 1.5 seconds, the request expires. The modal trace records native layer transitions and unexpected uninitialization, including cleanup of an orphan's own notification token.
Red marks unapplied focus, teal marks the applied finish and bright cyan marks applied focus. The runtime validates exact weapon and
fitted scope IDs before any change, and refreshes only the matching detail
column. Invalid catalogue counts fail closed (scope: 1–11, weapon: 1–128).

If a SKIN tab is missing, inspect the live UI diagnostics in the CET console:

```lua
print(Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService")):Diagnostics())
```

This reports the weapon and scope record names, materialized catalogue option
counts, whether their display widgets were found, whether the tabs have
settled, the most recent contextual V/R3 result, and the last popup geometry (host,
notification root, native scale and calculated tile unit), plus host/post input guard counts, late events, active modal state and decorative chrome cache hits.

For rapid-open/close input locks, capture the native modal lifecycle and the last 48 trace entries before leaving the affected screen:

```lua
print(Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService")):ModalTrace())
```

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

The picker chrome uses named native `inkShape` presets, generated once in Codeware's file depot as `skinshaker_palette_shapes_v7.inkshapecollection`. No runtime vertex-list mutation or raster strip approximation is used. If the collection cannot be loaded, the picker remains functional with square-corner frames. The picker chrome explicitly draws the opaque background, margin decoration, six convex vector-frame bands, then the full-width vertical divider in forward Ink child order. Its frame no longer uses a full-size red backing covered by a dark inset. The chrome is revealed after initial layout and cached independently of the notification; SKIN tabs still use native beveled presets. Applied appearances use the game's equipped-item atlas pattern with focus-sensitive tint opacity. Palette diagnostics report the collection load state under `Shapes`.

To inspect native equipped/highlight textures without changing the inventory, run in CET while the weapon detail screen is open:
```lua
print(Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService")):TextureDiagnostics())
```
The report includes the actual atlas resource hash, part name, visibility, opacity, tint and dimensions; it does not load or copy assets.
