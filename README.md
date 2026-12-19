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
- `res-packs/scp/`: optional shared SCP appearance-only records and archives.
  Existing Items.SCP_ / Items.SCPI_ IDs, atlas paths and ArchiveXL tags remain
  unchanged. They are preview sources, never inventory replacements.
- `res-packs/sss/`: optional Skin Shaker Scopes source, presets and generator.
  Its generated install directory is `res-packs/sss/build/` (ignored by Git).
  Neither resource pack is required to use native weapon looks.
- Run `python3 tools/package.py` to package runtime and SCP separately by
  default. Select individual ZIPs using `--component runtime`,
  `--component scp`, or `--component sss` (repeat to select multiple).
  SSS must first be locally built or imported. Each selected component
  becomes its own date-versioned ZIP in `dist/`, with generated
  MO2 `meta.ini` metadata at the archive root. The version is the HEAD
  commit's UTC committer date and the number of first-parent commits on
  that date, including HEAD. Rebuilding the same commit retains its version.
  Use a full Git checkout, or override with `--version d2026.12.18.3`.
  Nexus mod ID defaults to 0 until publication; pass `--mod-id ID` to
  set the published ID. Nexus assigns actual file IDs on upload, so the
  package does not invent them. MO2 may substitute download metadata when installing.

Requires Cyber Engine Tweaks, REDscript, Codeware, TweakXL and ArchiveXL
(for the look-tag and secret-look patches). The filtered SCP and generated SSS packs are optional.
Install only the packs you want. Do not copy the full SkinChangerPlus distribution
into the game alongside it. The optional custom-scope material pack is
recognised by its original archive name. See the Custom Scopes section below.

## Mod settings (optional)

Install [Mod Settings](https://github.com/jackhumbert/mod_settings) to expose
six persistent options under Skin Shaker:

- **Keyboard picker shortcut:** native key capture (default V).
- **Controller picker shortcut:** native button capture (default right stick
  press). Use a Mod Settings version with gamepad binding support.
  Choose the appropriate input device for each row. Overlapping custom
  bindings may also trigger their normal game or mod action; rebind if needed.
- **Show SKIN buttons:** on by default; hiding both weapon and scope tabs
  leaves the contextual shortcuts and their native hints available.
- **Hide native looks covered by packs:** on by default. Turn off to show native
  counterparts of installed resource-pack finishes; native/native deduplication
  and safety exclusions still apply. Takes effect on the next picker opening.
- **Reassembly animation:** Instant (default), Normal, or First equip.
  This controls intentional appearance-change reassembly, not passive save recovery.
- **Debug logging:** off by default; enables all debug categories when on.
  Support can still request individual categories via the existing CET command.

Settings apply without a restart; the menu values are synced on runtime startup
and changed values are applied to subsequent requests. Without Mod Settings,
existing defaults and CET console configuration remain available.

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
when switching between keyboard and gamepad or changing a binding. Native hint refreshes may
remove the row; only a missing row is recreated. Transient hover-out events
do not clear focus; focusing another item, changing the targeted item identity
or leaving the detail screen does. Both hotkeys use the same validated item
identity. The pad's sort/sell-junk actions are intercepted during eligible focus
when R3 is bound, or while the modal is active and during its short R3 guard. Other custom key conflicts are left to the player. The native key
capture rows use `EInputKey` values directly; no Input Loader mapping is needed.
The titleless compact picker uses the SKIN tab's left edge and equipped tile's top edge as its anchor, centers when
space is limited, and does not dim the inventory. It preserves native notification
scaling and validates the actual drawn tile bounds in the panel's parent coordinate space for alignment and height scaling (falling back to the original layout model when transforms disagree) (313 x 98 weapon
and 96 x 98 scope cells at the 1080p reference). Each thumbnail has a small bottom-left provenance overlay (native, SCP, or SSS), without reducing its image area. The full grid is built once on opening in bounded batches, with a persistent atlas-backed image for each finish. A native clipped scroll area and slider provide smooth scrolling; wheel and arrow navigation request a smooth row offset. Images fade in as their initial layout settles, and neither scrolling nor focus reloads an atlas. The modal releases its item grid and controllers on dismissal; only the noninteractive decorative frame canvas is retained, keyed by its dimensions, for reuse within the detail screen. The first reveal warms the native shapes for 100 ms; cached chrome uses 40 ms. Once geometry and the widget grid are assembled, the opaque chrome is revealed immediately; individual atlas images continue fading in without delaying the window.
the Close control is right aligned beside the shared caption inside the opaque, native vector-beveled picker body. It has a frame only on hover. The applied or focused
finish name is shown in a shared caption below the grid. The vanilla hint rows are temporarily hidden while the picker is open, replaced by native Reset / Apply / Back hints inside the native hint holder. If native hint creation fails, the original rows remain intact. The action glyphs follow the game's current input device. It retains Codeware's
modal notification input ownership: ordinary inventory arrow navigation is
untouched outside the picker, and press, hold, repeat, and release are
consumed while it is open. Arrow keys move focus on press, Enter confirms,
C or Esc cancels, and clicking outside dismisses the picker. Press **X** or
**R3** inside the picker to restore the original appearance and close the modal;
there is no separate reset tile. With the default controller shortcut, two
distinct R3 presses open the picker and reset the focused item. Closing hides the opaque panel immediately while retaining the native notification and its input shield for at least 60 ms. The modal then waits for a short quiet interval and key releases (bounded to 750 ms), completes the Codeware detach/hidden callbacks on the update loop, and guards late native navigation and confirm/cancel events for 350 ms. Fresh physical presses cancel the relevant guard. Pressing the configured picker shortcut during the close transition queues reopening the same validated item after native teardown. The first request opens without private reflection; after the first native attach, subsequent requests wait for the observed notification parent to leave the actual native children list and for the child count to return to its baseline for at least 50 ms. If that does not happen within 1.5 seconds, the request expires. Unexpected uninitialization still defers cleanup of the orphan's own notification token.
Red marks unapplied focus, teal marks the applied finish and bright cyan marks applied focus. The runtime validates exact weapon and
fitted scope IDs before any change, and refreshes only the matching detail
column. Invalid catalogue counts fail closed (scope: 1–64, weapon: 1–128).

For support, a compact read-only status check is still available in the CET console:

```lua
print(Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService")):Diagnostics())
```

It reports readiness, screen and focus state, modal/orphan/queued-open flags,
shape resource state and settled tabs. Continuous UI traces, geometry reports,
event counters and texture dumps have been removed.

The original console commands remain available for testing:

```lua
print(GetMod("SkinShaker").weapon_looks(0))
print(GetMod("SkinShaker").weapon_skin(0, "native:103789420054").message)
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

The palette preserves shipped appearance records and augments them with
real vanilla weapon donors. A one-time stock record scan uses the native
2.5/Phantom Liberty weapon ID index. Donors must match the original's
appearance resource, entity name and item type. Native implicit appearances
(None in TweakDB) are grouped by their CName visual-tag sets; native explicit
appearances also compare their appearance name. Existing SCP finishes within
a visual-tag group remain independently selectable. The original's tag group
is not added again. The optional pack coverage filter also uses explicit
`scpLookFrom` donor relationships; disabling it leaves native/native
deduplication in place. Quest, hidden, left-hand, multiplayer/internal and
iconless donor records are excluded. In ambiguous shared resources (Nue,
Masamune, Saratoga, Knife), the existing reviewed SCP line mapping is retained
and additional native donors are deferred.

A native donor is identified by its raw TweakDBID (`native:<number>` in
the CET catalogue); its display label is not an appearance assignment.
The original ItemID, donor ID and nonempty preference marker are stored in
the existing runtime system, and the same preview pipeline resolves actual
meshes, materials and decals. No donor gameplay stats or inventory item
replacement are used. During pre-release cleanup, a retired SCP record is
no longer selectable and missing saved donors fall back to the original.
Modded donor records and legacy inventory records are not
supported. In-game verification is still required for newly discovered
donors. The pre-release cleanup retired the regular SCP Dex record and 50
additional regular SCP records after matching live preview signatures and
checking that the native replacements would remain selectable in the base
catalogue. The other 33 matching pairs and 16 distinct pairs from the batch
audit remain untouched. Unreferenced UIIcon aliases were removed; shared
icons, iconic copies and compiled archives remain. See
`tools/native-overlap-retired.tsv` for the retired record/donor pairs.

For development, open inventory item mode with the picker closed and run
`GetMod("SkinShaker").native_overlap_audit("start", 10)` to inspect the first
ten regular SCP/native donor pairs without changing inventory or saved
finishes. Use `"status"`, `"cancel"`, or `"rows"` to retrieve the TSV rows;
optional third argument to `"start"` is the one-based starting offset.
A MATCH identifies equal unique mesh signatures, not automatic permission
to delete a donor. Check native catalogue eligibility and shared assets too.

## Optional Skin Shaker Scopes (SSS)

Build from your local game assets with the restored generator and editable
presets in [res-packs/sss](res-packs/sss/README.md):

```sh
make sss-build GAME="/path/to/Cyberpunk 2077"
make sss
```

Alternatively, reuse a previously generated `SkinChangerPlus-CustomScopes.zip`
without WolvenKit:

```sh
python tools/import-scope-pack.py /path/to/SkinChangerPlus-CustomScopes.zip --stage
python tools/package.py --component sss
```

The importer verifies the cosmetic records and patches, copies the compiled
archive and ArchiveXL patch byte-for-byte, and omits the legacy REDscript
catalogue. The new builder emits `Items.SSS_` cosmetic IDs and an additive
`SkinShaker.customScopeLookNames` manifest. The runtime supplies the typed
manifest seed even without SCP installed. SSS can be installed alongside
the runtime with or without SCP; all 16 models use native game stock icons,
so no shared SCP archive or icon definitions are needed.
The default build creates 22 matte-black cosmetic records across 16 models;
importing a previous binary pack preserves its previous colors and visual tags,
while moving the cosmetic record IDs into SSS. The generated archive now uses
`SSS_CustomScopes.archive` and `sss_custom_scopes` depot paths. Replace the old
SSS pack and update the runtime together; old custom preferences will revert
to the original finish. Different binary add-ons must have non-conflicting
archive/resource paths.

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

## IronFixer (experimental runtime library)

The first extraction separates visual operations from SkinShaker's saved
finish choices. The CET module `lib/ironfixer.lua` consumes value-only
mesh recipes: `{hash = "<decimal resource hash>", appearance = "<mesh appearance>"}`
with an optional exact component name. It exposes `describe`, `capture`,
`apply`, `restore`, `previewSource` and a caller-owned refresh scheduler.
It holds no inventory IDs, native handles or saved preferences, and never
edits TweakDB, shared material arrays or equipment slots.

`lib/scope_appearance.lua` translates the native scope housing hashes and
mesh-name aliases into those recipes. `shaker/scope_transmog.lua` is the
first client; it remains responsible for saved choices and resolving actual
fitted scope IDs. The REDscript preview identity bridge compares native
preview IDs ignoring only the display unique counter. If unavailable, the
exact preview-ID path remains available; ambiguous matches are rejected.
Lifecycle events request a bounded retry burst, with the original 250 ms
poll as a fallback. Normal reconciliation does not flush material caches.

For CET diagnostics, `GetMod("SkinShaker").ironfixer` and
`GetMod("SkinShaker").ironfixer_scope` expose the two tables.
Run `lua tools/test_ironfixer.lua`, `lua tools/test_scope_transmog.lua` and
`lua tools/test_weapon_transmog.lua`
from the repository root for offline mock tests.

The weapon client now lives under `shaker/weapon_transmog.lua` as well.
It uses IronFixer's caller-owned `newAppearanceBank` (bounded asynchronous
mesh appearance-name cache) and `reconcileMap` (exact donor matching,
compatibility checks and component application). It also shares preview
identity matching with the scope client. The bank is reset on the existing
weapon session boundary; no item or rendered entity is retained by it.

This extraction deliberately does not migrate the weapon geometry,
decal or hidden native appearance resolver pipelines, alter scope archives,
or force native assembly invalidation. The generic capture/restore API is
available but the scope reset still uses the original re-equip path.
Game-side lifecycle and REDscript bridge behavior require in-game validation.
