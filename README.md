# Weapon and Scope Skin Changer Plus

This branch contains the standalone [Skin Changer Plus by gramersssss](https://www.nexusmods.com/cyberpunk2077/mods/34227), based on s1spa's original Weapon Skin Changer. Do not install both. The Plus mod page is the reference for its additional features; the original usage and modding notes are retained below.

A framework mod for Cyberpunk 2077 that lets you swap weapon skins directly from the inventory — no console commands, no game restarts.

Open your inventory, select a weapon, and hit the **SKIN CHANGER** button. A popup shows all available skins for that weapon. Click one to swap.

Stats, upgrades, attachments and item level are preserved after the swap.

---

## Requirements

- [Cyber Engine Tweaks](https://www.nexusmods.com/cyberpunk2077/mods/107)
- [ArchiveXL](https://www.nexusmods.com/cyberpunk2077/mods/4198)
- [TweakXL](https://www.nexusmods.com/cyberpunk2077/mods/4197)
- [Codeware](https://www.nexusmods.com/cyberpunk2077/mods/7780)
- [RedFunctions](https://www.nexusmods.com/cyberpunk2077/mods/32312) (0.7.0 or newer, built for your game patch)

---

## Installation

1. Install all requirements listed above
2. Remove any existing base `SkinChanger` CET and `cp77skinchanger` REDscript folders, then extract the built ZIP into your Cyberpunk 2077 directory
3. Launch the game

From a source checkout, run `make` (requires Python 3 and Make) to generate the record-name catalogue and create `dist/SkinChangerPlus.zip`. The raw GitHub source ZIP is not an install package.

---

## How to use

1. Open **inventory**
2. Hover over any weapon — a **SKIN CHANGER** button appears
3. Click it — a popup opens with all available skins for that weapon
4. Click a skin to apply it

---

## For modders — adding your skin

Skin Changer automatically discovers any TweakDB record that follows the naming pattern `Items.Preset_[WeaponFamily]_[SkinName]`. No registration, no config file needed.

### Minimum required YAML record

```yaml
Items.Preset_Nue_MySkin:
  $base: Items.Preset_Nue_Default
  appearanceResourceName: my_skin_app   # key from your factory CSV
  visualTags:
    - Default
  slotPartList:
    - Items.HandgunPossibleScopesList
    - Items.RangedWeaponPossibleMuzzleList
  slotPartListPreset:
    - Items.Preset_Nue_Default_inline0
    - Items.Preset_Nue_Default_inline1
    - Items.Preset_Nue_Default_inline2
    - Items.Preset_Nue_Default_inline3
```

**Rules:**
- Record name must follow `Items.Preset_[WeaponFamily]_[SkinName]` — the family token (`Nue`, `Liberty`, `Unity`, etc.) must match the base weapon
- Do **not** add `IconicWeapon` tag — the mod filters those out automatically
- `appearanceResourceName` must be a valid key registered in your ArchiveXL factory CSV
- Appearance only — no custom stats, no vendor entries needed

### How discovery works

On popup open, `VariantFamilyResolver` scans all `gamedataWeaponItem_Record` entries in TweakDB and filters by four conditions: same weapon family, same rarity tier, no `IconicWeapon` tag, non-empty `appearanceResourceName`. If all pass — your skin appears in the popup.

### Display name

Derived automatically from the record name. `Items.Preset_Nue_DesertEagle` → **"Desert Eagle"**. Underscores become spaces.

### Custom icon (optional)

Add to your record:
```yaml
wssSkinIconPath: my_mod\icons\my_skin_icon.inkatlas
wssSkinIconPart: icon_part_name
```

Falls back to the weapon's default HUD icon if not set.

---

## Wiki

Full documentation, guides and examples: **[GitHub Wiki](../../wiki)**

---

## Credits

Built with [RedScript](https://github.com/jac3km4/redscript), [Cyber Engine Tweaks](https://github.com/maximegmd/CyberEngineTweaks), [ArchiveXL](https://github.com/psiberx/cp2077-archive-xl), [Codeware](https://github.com/psiberx/cp2077-codeware).
