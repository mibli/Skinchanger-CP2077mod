import Codeware.UI.*


// Core-логіка: сервіси, дані про варіанти, перевірка приєднань,
// міст до CET, хуки на інвентар. Сама побудова UI-попапу
// (SCPInventoryPopup, SCPMessagePopup, SCPUILabels) винесена в
// окремий файл UI/SkinSwapperMenu.reds — обидва файли компілюються
// в одному глобальному просторі імен redscript, тож перехресні
// посилання між класами працюють без додаткових import.


class SCPVariantOption extends IScriptable {
  public let id: String;
  public let label: String;
  // Which look of this skin the cell stands for. The game chooses a skin's look
  // from the item's rng_seed, so a fixed seed here = the same gun every time.
  public let seed: Int32;
  // 1.7.8-cwc-test1 COLOURS tab (PREVIEW / WIP): a cell that stands for a Custom Weapon Colours preset, not a look.
  // It is never selected, applied or previewed by SCP (core/ColourPresets.reds).
  public let isColourPreset: Bool;
  public let presetName: String;
  public let presetStyle: String;
  public let presetColors: array<Float>;   // r, g, b for each colour shown as a stripe
  public let presetMaterial: String;      // 1.7.9-test5: "gold" / "metal" / "" (badge on the cell)
  public let pictureId: String;            // the look whose picture stands for the preset's base style

  public static func Create(id: String, label: String, seed: Int32) -> ref<SCPVariantOption> {
    let self = new SCPVariantOption();
    self.id = id;
    self.label = label;
    self.seed = seed;
    return self;
  }
}

abstract class SCPInventoryVariants {
  public static func IsCraftableBaseID(baseId: String) -> Bool {
    return StrLen(baseId) > StrLen("Items.Craftable_") && StrCmp(StrMid(baseId, 0, StrLen("Items.Craftable_")), "Items.Craftable_") == 0;
  }

  public static func EndsWith(text: String, suffix: String) -> Bool {
    let textLen = StrLen(text);
    let suffixLen = StrLen(suffix);
    if suffixLen == 0 || textLen < suffixLen {
      return false;
    }

    return StrCmp(StrMid(text, textLen - suffixLen, suffixLen), suffix) == 0;
  }

  public static func PrettifyVariantSuffix(suffix: String) -> String {
    return StrReplace(suffix, "_", " ");
  }


  // варіанти беруться з SCPVariantFamilyResolver.GetFamilyVariantsByTDBID -
  // реального сканування TweakDB за appearanceResourceName + токен родини +
  // тір рідкості (п'ять фільтрів, підтверджено на 8 моделях зброї,
  // деталі в documentation_plan_v3.md, розділ 4, Крок 2).

  public static func GetVariants(baseId: String) -> array<ref<SCPVariantOption>> {
    return SCPInventoryVariants.GetVariantsCached(baseId, false);
  }

  public static func GetIconicVariants(baseId: String) -> array<ref<SCPVariantOption>> {
    return SCPInventoryVariants.GetVariantsCached(baseId, true);
  }

  private static func GetVariantsCached(baseId: String, iconic: Bool) -> array<ref<SCPVariantOption>> {
    let cache = SCPVariantCache.Get();
    let lookupId: String = SCPInventoryVariants.VanillaIdFor(baseId);
    let variants: array<ref<SCPVariantOption>>;

    if IsDefined(cache) && cache.HasVariants(lookupId, iconic) {
      return cache.GetVariants();
    }

    // 1.7.8-test3: a gun of a mass-made set (Iconic Weaponsmith) gets its look records now, the first time it is
    // looked at (core/SkinOnDemandLooks.reds). Does nothing for every other gun.
    let onDemand: ref<SCPOnDemandLooks> = SCPOnDemandLooks.Get();
    if IsDefined(onDemand) {
      onDemand.Ensure(lookupId);
    }

    variants = SCPInventoryVariants.GetVariantsFor(lookupId, iconic);
    if IsDefined(cache) {
      cache.StoreVariants(lookupId, iconic, variants);
    }
    return variants;
  }

  public static func IsPinnedId(recordId: String) -> Bool {
    return SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.PinnedPrefix());
  }

  // A gun that already wears one of our looks is a pinned record, e.g.
  // Items.SCP_Preset_Testera_Pimp__pimp1. Everything that works out a weapon's family
  // expects the vanilla record, so translate back: Items.Preset_Testera_Pimp.
  // Without this the family match fell back to "same appearance file" and listed
  // crafting records, test records and our own pinned records as separate guns.
  public static func VanillaIdFor(recordId: String) -> String {
    let prefix: String = SCPInventoryVariants.PinnedPrefix();
    let separator: String = SCPInventoryVariants.PinnedSeparator();
    let inner: String;
    let parts: array<String>;
    let name: String;
    let i: Int32 = 0;

    // A Krausser gun wearing another look (Items.SCPK_Preset_Ajax_Krausser__pimp1) is still that
    // Krausser gun: Items.Preset_Ajax_Krausser. A plain gun wearing a Krausser gun's own paint without the
    // bonus (Items.SCPN_Preset_Ajax_Default__krausser, the bonus button's "remove") is Items.Preset_Ajax_Default.
    if SCPInventoryVariants.IsKrausserLookId(recordId) {
      // 1.7.6-test4: a Krausser record wearing a look of a gun that is its own line (the Shigure's looks on the
      // Krausser Saratoga) is still that gun - Items.Preset_Saratoga_Arasaka_2077, not the Saratoga.
      let ownLine: String = SCPInventoryVariants.KrausserLineGun(recordId);
      if StrLen(ownLine) > 0 {
        return ownLine;
      }
      prefix = SCPInventoryVariants.KrausserLookPrefix();
    } else {
      if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.PlainKrausserPaintPrefix()) {
        prefix = SCPInventoryVariants.PlainKrausserPaintPrefix();
      } else {
        if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.BonusLookPrefix()) {
          prefix = SCPInventoryVariants.BonusLookPrefix();     // Items.SCPB_Preset_Nova_Neon__neon1 -> Items.Preset_Nova_Neon
        } else {
          if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicLookPrefix()) {
            prefix = SCPInventoryVariants.IconicLookPrefix();  // Items.SCPI_Preset_Overture_Kerry__neon1 -> Items.Preset_Overture_Kerry
          } else {
            if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicBonusPrefix()) {
              prefix = SCPInventoryVariants.IconicBonusPrefixOf(recordId); // Items.SCPJ_Legendary_Copperhead_Genesis__original -> Items.Legendary_Copperhead_Genesis
            } else {
              if !SCPInventoryVariants.IsPinnedId(recordId) {
                return recordId;
              }
            }
          }
        }
      }
    }

    inner = StrMid(recordId, StrLen(prefix), StrLen(recordId) - StrLen(prefix));
    parts = StrSplit(inner, separator);
    if ArraySize(parts) < 2 {
      return recordId;
    }

    // everything before the last separator is the vanilla record name
    while i < ArraySize(parts) - 1 {
      if i > 0 {
        name += separator;
      }
      name += parts[i];
      i += 1;
    }
    return "Items." + name;
  }

  public static func BeginsWith(text: String, prefix: String) -> Bool {
    let prefixLen = StrLen(prefix);
    if prefixLen == 0 || StrLen(text) < prefixLen {
      return false;
    }

    return StrCmp(StrMid(text, 0, prefixLen), prefix) == 0;
  }

  // 1.7.10-test9 (Alfabarh, 9 Dec): ANOTHER MOD's copy of one of our look records. PreemWeaponsmith copies every
  // weapon record as <record>_PreemTech / _PreemSmart / _PreemPower, ours included, and the copies keep our name at
  // the front (Items.SCP_Preset_Nue_Pimp__pimp2_PreemTech, Items.SCPI_Preset_X__neon1_PreemSmart). Matched on our
  // prefix they came up as extra looks: Nue Neon listed 24, Achilles 33, "Pimp 2 PreemTech" beside an identical
  // "Pimp 2". Not tied to Preem's words: a name is a copy when cutting its look part at an "_" leaves a record that
  // exists AND wears the same look (appearanceName). The look check keeps our own pairs apart - Baton
  // __alpha / __alpha_murphy, Pozhar __legendary / __legendary_painted are different looks. Only names whose look
  // part has an "_" cost anything (a record lookup per "_"), so this is cheap on the ~4,500 names.
  public static func IsOtherModsCopy(name: String) -> Bool {
    let cut: Int32 = StrFindLast(name, SCPInventoryVariants.PinnedSeparator());
    let lookStart: Int32;
    let k: Int32;
    let app: CName;
    let haveApp: Bool = false;
    if cut < 0 {
      return false;
    }
    lookStart = cut + StrLen(SCPInventoryVariants.PinnedSeparator());
    k = StrLen(name) - 1;
    while k > lookStart {
      if StrCmp(StrMid(name, k, 1), "_") == 0 {
        let source: String = StrLeft(name, k);
        if IsDefined(TweakDBInterface.GetRecord(TDBID.Create(source))) {
          if !haveApp {
            app = TweakDBInterface.GetCName(TDBID.Create(name + ".appearanceName"), n"");
            haveApp = true;
          }
          if Equals(TweakDBInterface.GetCName(TDBID.Create(source + ".appearanceName"), n""), app) {
            return true;
          }
        }
      }
      k -= 1;
    }
    return false;
  }

  // Our pinned records are named "<PINNED_PREFIX><vanilla record name><PINNED_SEPARATOR><appearance>",
  // e.g. Items.SCP_Preset_Testera_Pimp__pimp2. They come from the mod's own tweak
  // file: each one is the vanilla record with a single appearance nailed down, so
  // the game has nothing left to pick at random.
  public static func PinnedPrefix() -> String { return "Items.SCP_"; }
  public static func PinnedSeparator() -> String { return "__"; }

  // Krausser guns keep their bonus through a skin change (28 Sep 2026): Items.SCPK_<Krausser record>__<look>
  // is the Krausser record wearing that look (core/SkinKrausserRecords.reds, generated by
  // tools/make-krausser-records.py). A different prefix on purpose, so no plain gun ever lists one.
  public static func KrausserLookPrefix() -> String { return "Items.SCPK_"; }
  public static func PlainKrausserPaintPrefix() -> String { return "Items.SCPN_"; }

  // Guns with no Krausser version: plain look + Items.KrausserBonusStats (core/SkinBonusRecords.reds).
  public static func BonusLookPrefix() -> String { return "Items.SCPB_"; }

  // Iconic guns wearing another look of their family, keeping their stats and ability (1 Oct 2026):
  // Items.SCPI_<iconic record>__<look>, made by core/SkinIconicRecords.reds (tools/make-iconic-records.py).
  // Only an iconic's own picker lists them; a plain gun never does.
  public static func IconicLookPrefix() -> String { return "Items.SCPI_"; }

  // An iconic with the Krausser bonus (Gary, 1 Oct 2026), made by core/SkinIconicRecords.reds:
  // Items.SCPJ_<iconic>__<look> = its SCPI_ look + the bonus; Items.SCPJ_<iconic>__original = its own look + the bonus.
  // Paired by name, not by a table: ~1,600 pairs would make every lookup (each picker cell) slow.
  // A few use a backup name, Items.SCPJ2_ / SCPJ3_: their first name's flats shared a TweakDBID (CRC32 + length)
  // with another flat of ours (TweakXL "hash collision", test6). tools/collisions-from-tweakxl-log.py lists them.
  // IconicBonusPrefix() is the family ("Items.SCPJ"); IconicBonusPrefixOf() the one a record really uses.
  public static func IconicBonusPrefix() -> String { return "Items.SCPJ"; }
  public static func IconicBonusOwnLook() -> String { return "original"; }

  // "Items.SCPJ2_Preset_X__neon1" -> "Items.SCPJ2_"
  // (Compares with the three known prefixes. test7 split on "_" instead, but StrSplit drops the empty piece
  // before "Items.SCPJ_"'s underscore, so every normal SCPJ_ record read as "Items.SCPJLegendary_" and an iconic
  // with the bonus lost its picker: "iconic, no variations" on Gary's Psalm in Pimp 1, 1 Oct 21:16.)
  public static func IconicBonusPrefixOf(recordId: String) -> String {
    let tries: array<String> = ["_", "2_", "3_"];
    for t in tries {
      if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicBonusPrefix() + t) {
        return SCPInventoryVariants.IconicBonusPrefix() + t;
      }
    }
    return "";
  }

  // The bonus record for "<iconic>__<look>" under whichever of its names exists, or "".
  private static func FindIconicBonusRecord(rest: String) -> String {
    let tries: array<String> = ["_", "2_", "3_"];
    for t in tries {
      let id: String = SCPInventoryVariants.IconicBonusPrefix() + t + rest;
      if SCPInventoryVariants.RecordExists(id) {
        return id;
      }
    }
    return "";
  }

  // The iconic record with the bonus flipped, or "" (not an iconic, melee, or no such record).
  public static func IconicBonusTwin(recordId: String) -> String {
    let twin: String;
    let rest: String;
    if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicLookPrefix()) {
      rest = StrMid(recordId, StrLen(SCPInventoryVariants.IconicLookPrefix()), StrLen(recordId));
      return SCPInventoryVariants.FindIconicBonusRecord(rest);
    }
    if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicBonusPrefix()) {
      if StrCmp(SCPInventoryVariants.PinnedAppearance(recordId), SCPInventoryVariants.IconicBonusOwnLook()) == 0 {
        twin = SCPInventoryVariants.VanillaIdFor(recordId);
      } else {
        rest = StrMid(recordId, StrLen(SCPInventoryVariants.IconicBonusPrefixOf(recordId)), StrLen(recordId));
        twin = SCPInventoryVariants.IconicLookPrefix() + rest;
      }
      if !SCPInventoryVariants.RecordExists(twin) {
        return "";
      }
      return twin;
    }
    if SCPInventoryVariants.BeginsWith(recordId, "Items.SCP") {
      return "";                         // one of our plain/Krausser records: not an iconic
    }
    return SCPInventoryVariants.FindIconicBonusRecord(SCPInventoryVariants.RecordNameOnly(recordId)
      + SCPInventoryVariants.PinnedSeparator() + SCPInventoryVariants.IconicBonusOwnLook());
  }

  // 1.7.6-test3 (RESTORE DEFAULT): for one of our iconic look copies, the iconic's own record in its own look -
  // Items.SCPI_X__look -> Items.X, Items.SCPJ_X__look -> Items.SCPJ_X__original (bonus kept; Items.X if that record
  // is missing). "" for anything else (vanilla records, Give 'Em Guns copies, plain looks, SCPJ_X__original itself).
  public static func IconicOwnFor(recordId: String) -> String {
    let own: String;
    let bonus: String;
    if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicLookPrefix()) {
      own = SCPInventoryVariants.VanillaIdFor(recordId);
      return SCPInventoryVariants.RecordExists(own) ? own : "";
    }
    if StrLen(SCPInventoryVariants.IconicBonusPrefixOf(recordId)) > 0
        && StrCmp(SCPInventoryVariants.PinnedAppearance(recordId), SCPInventoryVariants.IconicBonusOwnLook()) != 0 {
      own = SCPInventoryVariants.VanillaIdFor(recordId);
      if !SCPInventoryVariants.RecordExists(own) {
        return "";
      }
      bonus = SCPInventoryVariants.IconicBonusTwin(own);
      return StrLen(bonus) > 0 ? bonus : own;
    }
    return "";
  }

  // The Krausser bonus button: the record with the same look and the bonus flipped, if this game has it.
  // The 11 guns with a Krausser version use it (full Krausser stats); every other gun its SCPB_ twin.
  public static func KrausserTwinFor(recordId: String) -> String {
    let twin: String;
    if SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicLookPrefix())
        || SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.IconicBonusPrefix()) {
      return SCPInventoryVariants.IconicBonusTwin(recordId);
    }
    twin = SCPKrausserTwins.TwinFor(recordId);
    if StrLen(twin) == 0 {
      twin = SCPBonusTwins.TwinFor(recordId);
    }
    if StrLen(twin) == 0 {
      return SCPInventoryVariants.IconicBonusTwin(recordId);   // an iconic in its own look ("Original")
    }
    if !SCPInventoryVariants.RecordExists(twin) {
      return "";
    }
    return twin;
  }

  // A gun that has the bonus keeps it through a skin change (Gary, 29 Sep - as a Krausser gun does):
  // when the current record is a bonus look and the chosen look has a bonus twin, apply that twin.
  public static func KeepBonusLook(currentId: String, targetId: String) -> String {
    let twin: String;
    // an iconic with the bonus: the chosen look (an SCPI_ record or "Original") with the bonus too
    if SCPInventoryVariants.BeginsWith(currentId, SCPInventoryVariants.IconicBonusPrefix()) {
      twin = SCPInventoryVariants.IconicBonusTwin(targetId);
      if SCPInventoryVariants.BeginsWith(twin, SCPInventoryVariants.IconicBonusPrefix()) {
        return twin;
      }
      return targetId;
    }
    // 1.7.6-test4: a Shigure with the bonus (a Krausser Saratoga record, see KrausserLineGun): a plain Shigure look
    // (RESTORE DEFAULT's saved look) becomes its Krausser twin
    if StrLen(SCPInventoryVariants.KrausserLineGun(currentId)) > 0 {
      twin = SCPKrausserTwins.TwinFor(targetId);
      if SCPInventoryVariants.IsKrausserLookId(twin) && SCPInventoryVariants.RecordExists(twin) {
        return twin;
      }
      return targetId;
    }
    // 1.7.7 (RESTORE DEFAULT dropped the bonus on the 11 guns with a real Krausser version - nothing here handled them):
    // a gun with the bonus there wears a Krausser record (Items.SCPK_X_Krausser__look, Items.SCP_X_Krausser__look or
    // Items.X_Krausser itself). The chosen look becomes its Krausser twin when it has one; a target that is a Krausser
    // record already stays as it is.
    if SCPInventoryVariants.IsKrausserRecordGun(currentId) {
      twin = SCPKrausserTwins.TwinFor(targetId);
      if SCPKrausserTwins.TwinAddsBonus(twin) && SCPInventoryVariants.RecordExists(twin) {
        return twin;
      }
      return targetId;
    }
    if !SCPInventoryVariants.BeginsWith(currentId, SCPInventoryVariants.BonusLookPrefix()) {
      return targetId;
    }
    twin = SCPBonusTwins.TwinFor(targetId);
    if SCPInventoryVariants.BeginsWith(twin, SCPInventoryVariants.BonusLookPrefix()) && SCPInventoryVariants.RecordExists(twin) {
      return twin;
    }
    return targetId;
  }

  public static func IsKrausserLookId(recordId: String) -> Bool {
    return SCPInventoryVariants.BeginsWith(recordId, SCPInventoryVariants.KrausserLookPrefix());
  }

  // 1.7.7: a gun on one of the 11 Krausser records (the bonus is the record's own): Items.SCPK_X_Krausser__look,
  // Items.SCP_X_Krausser__look or the game's Items.X_Krausser. Not the plain paint Items.SCPN_X_Default__krausser.
  public static func IsKrausserRecordGun(recordId: String) -> Bool {
    return SCPInventoryVariants.IsKrausserLookId(recordId)
      || SCPInventoryVariants.EndsWith(SCPInventoryVariants.VanillaIdFor(recordId), "_Krausser");
  }

  // 1.7.7: does a gun of this record have the Krausser bonus (any kind: SCPK_ / SCPB_ / SCPJ*_ / a Krausser record)?
  public static func HasKrausserBonus(recordId: String) -> Bool {
    return SCPKrausserTwins.TwinAddsBonus(recordId) || SCPInventoryVariants.IsKrausserRecordGun(recordId);
  }

  // 1.7.6-test4 (Gary, 8 Nov: a Shigure after ADD KRAUSSER BONUS offered the Saratoga's looks). The Shigure has no
  // Krausser record of its own, so its bonus looks are Krausser SARATOGA records (Items.SCPK_Preset_Saratoga_Krausser__
  // shigure_2077 / __shigure_default) and the name-based mapping made the gun a Saratoga. For an SCPK_ record whose
  // plain twin belongs to a gun of its own line (VariantFamilyResolver.StandaloneLine: Shigure / Nowaki / Tamayura /
  // Boar Carver), that gun's game record ("" for every other record - only those two Shigure records today).
  public static func KrausserLineGun(recordId: String) -> String {
    let twin: String;
    let gun: String;
    if !SCPInventoryVariants.IsKrausserLookId(recordId) {
      return "";
    }
    twin = SCPKrausserTwins.TwinFor(recordId);
    if !SCPInventoryVariants.BeginsWith(twin, SCPInventoryVariants.PinnedPrefix()) {
      return "";
    }
    gun = SCPInventoryVariants.VanillaIdFor(twin);
    if StrLen(SCPVariantFamilyResolver.StandaloneLine(TDBID.Create(gun))) == 0 {
      return "";
    }
    return gun;
  }

  // The picker's cells for such a gun (above): each look pointed at its Krausser twin, so the bonus stays and the
  // look it wears shows as the current one. A new list - the cached one is shared with the plain gun. Any other gun:
  // the list as it is.
  public static func WithKrausserLineCells(baseId: String, variants: array<ref<SCPVariantOption>>) -> array<ref<SCPVariantOption>> {
    let out: array<ref<SCPVariantOption>>;
    if StrLen(SCPInventoryVariants.KrausserLineGun(baseId)) == 0 {
      return variants;
    }
    for v in variants {
      let twin: String = SCPKrausserTwins.TwinFor(v.id);
      if SCPInventoryVariants.IsKrausserLookId(twin) && SCPInventoryVariants.RecordExists(twin) {
        ArrayPush(out, SCPVariantOption.Create(twin, v.label, v.seed));
      } else {
        ArrayPush(out, v);
      }
    }
    return out;
  }

  public static func RecordExists(recordId: String) -> Bool {
    return IsDefined(TweakDBInterface.GetRecord(TDBID.Create(recordId)));
  }

  // On a Krausser gun, point every cell at the version of that look that keeps the Krausser record:
  // a look pinned on the Krausser record itself (Items.SCP_Preset_Ajax_Krausser__krausser) or its SCPK_
  // record. A look with neither stays as it is - it would give up the bonus, as every look did before.
  private static func UseKrausserLooks(vanillaId: String, variants: script_ref<array<ref<SCPVariantOption>>>) -> Void {
    let name: String = SCPInventoryVariants.RecordNameOnly(vanillaId);
    let separator: String = SCPInventoryVariants.PinnedSeparator();
    let i: Int32 = 0;
    while i < ArraySize(Deref(variants)) {
      let look: String = SCPInventoryVariants.PinnedAppearance(Deref(variants)[i].id);
      let own: String = SCPInventoryVariants.PinnedPrefix() + name + separator + look;
      let kept: String = SCPInventoryVariants.KrausserLookPrefix() + name + separator + look;
      if StrLen(look) > 0 {
        if SCPInventoryVariants.RecordExists(own) {
          Deref(variants)[i].id = own;
        } else {
          if SCPInventoryVariants.RecordExists(kept) {
            Deref(variants)[i].id = kept;
          }
        }
      }
      i += 1;
    }
  }

  // "Items.Preset_Testera_Pimp" -> "Preset_Testera_Pimp"
  private static func RecordNameOnly(recordId: String) -> String {
    let dotParts: array<String> = StrSplit(recordId, ".");
    if ArraySize(dotParts) == 0 {
      return recordId;
    }
    return dotParts[ArraySize(dotParts) - 1];
  }

  // "Items.SCP_Preset_Testera_Pimp__pimp2" -> "pimp2"
  public static func PinnedAppearance(pinnedId: String) -> String {
    let parts: array<String> = StrSplit(pinnedId, SCPInventoryVariants.PinnedSeparator());
    if ArraySize(parts) < 2 {
      return "";
    }
    return parts[ArraySize(parts) - 1];
  }

  // "Pimp" + "pimp2" -> "Pimp 2"; falls back to the raw appearance name when it is
  // not just the skin name with a number after it (e.g. "fratricide").
  private static func PinnedLabel(skinLabel: String, appearance: String) -> String {
    let lowerSkin: String = StrLower(skinLabel);
    let lowerAppearance: String = StrLower(appearance);

    if SCPInventoryVariants.BeginsWith(lowerAppearance, lowerSkin) {
      let tail: String = StrMid(appearance, StrLen(skinLabel), StrLen(appearance) - StrLen(skinLabel));
      if StrLen(tail) == 0 {
        return skinLabel;
      }
      return skinLabel + " " + tail;
    }

    return SCPInventoryVariants.TidyLookName(appearance);
  }

  // "military1" -> "Military 1", "neon_01" -> "Neon 01", "basic_aldecaldos" -> "Basic Aldecaldos".
  // The fallback used to print the raw name, so the Neurotoxin knife listed "military1 / neon1 / pimp1"
  // beside the Ajax's "Military 1 / Neon 1" (Gary's screenshots, 21 Sep).
  private static func TidyLookName(appearance: String) -> String {
    let words: array<String> = StrSplit(appearance, "_");
    let result: String = "";
    let w: Int32 = 0;

    while w < ArraySize(words) {
      let word: String = words[w];
      let len: Int32 = StrLen(word);
      if len > 0 {
        // split a trailing run of digits off a word that starts with letters: "pimp2" -> "pimp 2"
        let cut: Int32 = len;
        while cut > 0 && SCPInventoryVariants.IsDigit(StrMid(word, cut - 1, 1)) {
          cut -= 1;
        }
        if cut > 0 && cut < len {
          word = StrMid(word, 0, cut) + " " + StrMid(word, cut, len - cut);
        }
        word = StrUpper(StrMid(word, 0, 1)) + StrMid(word, 1, StrLen(word) - 1);
        if StrLen(result) > 0 {
          result += " ";
        }
        result += word;
      }
      w += 1;
    }
    return result;
  }

  private static func IsDigit(c: String) -> Bool {
    return StrContains("0123456789", c) && StrLen(c) == 1;
  }

  // A gun the game gave a random look is wearing one of its record's own looks. When the record has only
  // ONE pinned look, that is the look it wears: its pinned record (else ""). The bonus button uses this,
  // because the game does not report the look of a gun that is not in V's hands (bonus.txt, 29 Sep:
  // GetItemAppearance returned None for a Quasar in the inventory).
  public static func OnlyPinnedLookOf(vanillaId: String) -> String {
    let pinned: array<TweakDBID> = SCPInventoryVariants.PinnedRecordsFor(vanillaId);
    if ArraySize(pinned) == 1 {
      return SCPRecordNames.Of(pinned[0]);
    }
    return "";
  }

  // Every pinned record for one vanilla record, in TweakDB order. Reads the index
  // SCPVariantCache builds once, rather than walking all ~1,800 weapon records again.
  public static func PinnedRecordsFor(vanillaId: String) -> array<TweakDBID> {
    let found: array<TweakDBID>;
    let prefix: String = SCPInventoryVariants.PinnedPrefix() + SCPInventoryVariants.RecordNameOnly(vanillaId) + SCPInventoryVariants.PinnedSeparator();
    let cache = SCPVariantCache.Get();
    let ids: array<TweakDBID>;
    let names: array<String>;
    let i: Int32 = 0;

    if IsDefined(cache) {
      ids = cache.GetPinnedIds();
      names = cache.GetPinnedNames();
    }

    while i < ArraySize(names) {
      if SCPInventoryVariants.BeginsWith(names[i], prefix) {
        ArrayPush(found, ids[i]);
      }
      i += 1;
    }

    return found;
  }

  private static func GetVariantsFor(baseId: String, iconic: Bool) -> array<ref<SCPVariantOption>> {
    let variants: array<ref<SCPVariantOption>>;
    let weaponTDBID: TweakDBID = TDBID.Create(baseId);
    let recordIDs: array<TweakDBID>;
    // A look can be pinned on more than one record of the same family, and the picker then listed it
    // once per record: the plain Knife showed Military and Military 2 TWICE, from Preset_Knife_Default
    // and Preset_Knife_Military (Gary, 22 Sep). One cell per LOOK - the first record that pins it wins.
    // The knife is the only family in the shipped set where this happens.
    let seenLooks: array<String>;
    let i = 0;

    if iconic {
      return SCPInventoryVariants.GetIconicLooks(baseId);
    }

    // 1.7.5: a MODDED gun (not one of the game's own records) with look records of its own (core/SkinModdedLooks.reds:
    // Items.SCP_<its record>__<look>) is offered only those, so a skin change keeps it that gun. Also a Give 'Em Guns
    // copy "GiveEmGuns.Items.X": PinnedRecordsFor reads the last name part, so it gets X's looks.
    let cache0 = SCPVariantCache.Get();
    if IsDefined(cache0) && !cache0.IsGameWeapon(weaponTDBID) {
      let own: array<TweakDBID> = SCPInventoryVariants.PinnedRecordsFor(baseId);
      if ArraySize(own) > 0 {
        let label0: String = SCPInventoryVariants.PrettifyVariantSuffix(SCPVariantFamilyResolver.GetVariantDisplayLabel(weaponTDBID));
        for o in own {
          let ownId: String = SCPRecordNames.Of(o);
          let look0: String = SCPInventoryVariants.PinnedAppearance(ownId);
          if !ArrayContains(seenLooks, look0) {
            ArrayPush(seenLooks, look0);
            let from0: String = SCPInventoryVariants.LookFromLabel(ownId);
            ArrayPush(variants, SCPVariantOption.Create(ownId,
              StrLen(from0) > 0 ? from0 : SCPInventoryVariants.PinnedLabel(label0, look0), 0));
          }
        }
        SCPInventoryVariants.SortForDisplay(variants);
        return variants;
      }
    }
    recordIDs = SCPVariantFamilyResolver.GetFamilyVariantsByTDBID(weaponTDBID);

    while i < ArraySize(recordIDs) {
      let candidateId: String = SCPRecordNames.Of(recordIDs[i]);
      let candidateLabel: String = SCPInventoryVariants.PrettifyVariantSuffix(SCPVariantFamilyResolver.GetVariantDisplayLabel(recordIDs[i]));
      let pinned: array<TweakDBID>;

      // An iconic shares the family's appearance file, so the family scan finds it, but it is a
      // different weapon with its own stats and abilities - offering it as a "skin" would convert the
      // player's weapon into it. The plain Hammer was listing Sasquatch's Hammer this way and so looked
      // like it had a second skin when it has none (Gary, 18 Sep). The iconic picker (GetIconicVariants)
      // is the path that deliberately does list them. (No `continue` in redscript, hence the nesting.)
      let skipIconic: Bool = !iconic && SCPVariantFamilyResolver.IsIconicWeapon(recordIDs[i]);
      // 1.7.5: another MODDED gun on this model has look records of its own now (SkinModdedLooks) - those are that
      // gun, never offered to this one.
      if !skipIconic && StrCmp(candidateId, baseId) != 0 && IsDefined(cache0) && !cache0.IsGameWeapon(recordIDs[i]) {
        skipIconic = true;
      }

      // Pinned (and test) records carry the same appearance file as the guns they
      // come from, so the family scan finds them too. They are listed under their
      // vanilla record, never as guns of their own.
      if !skipIconic && !SCPInventoryVariants.IsPinnedId(candidateId) {
        pinned = SCPInventoryVariants.PinnedRecordsFor(candidateId);
        if ArraySize(pinned) > 0 {
          // One cell per look that actually exists, each one fixed.
          let p: Int32 = 0;
          while p < ArraySize(pinned) {
            let pinnedId: String = SCPRecordNames.Of(pinned[p]);
            let appearance: String = SCPInventoryVariants.PinnedAppearance(pinnedId);
            if !ArrayContains(seenLooks, appearance) {
              ArrayPush(seenLooks, appearance);
              let fromLabel: String = SCPInventoryVariants.LookFromLabel(pinnedId);
              ArrayPush(variants, SCPVariantOption.Create(pinnedId,
                StrLen(fromLabel) > 0 ? fromLabel : SCPInventoryVariants.PinnedLabel(candidateLabel, appearance), 0));
            }
            p += 1;
          }
        }
        // A record with no pinned entry used to be offered anyway, labelled "(random)", leaving the
        // game to choose its look. In practice those cells were the mod's worst feature: they have no
        // picture, they cannot promise what you will get, and one weapon can carry ten of them that
        // are really two looks - a quest machete listed MA WAT NID 03 / MQ030 five times each, all
        // resolving to just `maelstrom` and `default` (Gary, 18 Sep). Sasquatch's Hammer arrived the
        // same way. They are now dropped, so a weapon shows only looks it can actually pin.
        //
        // This is a stopgap for shipping, NOT the answer. The real fix is section 3 item 1 of HANDOFF:
        // generate a pinned entry per LOOK rather than per record, which brings these back properly -
        // with pictures, fixed results and no junk - and adds ~379 looks we cannot offer today.
        // To restore the old behaviour, push an option here with `candidateLabel + " (random)"`.
      }

      i += 1;
    }

    if !iconic && SCPInventoryVariants.EndsWith(baseId, "_Krausser") {
      SCPInventoryVariants.UseKrausserLooks(baseId, variants);
    }

    SCPInventoryVariants.SortForDisplay(variants);
    return variants;
  }

  // An iconic gun's picker: "Original" (the vanilla record, its own look) and every look its SCPI_ records
  // wear. Listed from those records rather than from the family scan, which also matches the tier and so
  // found nothing for a Legendary iconic. Empty when the gun has none (single-look iconics: Jackie's Nue...).
  private static func GetIconicLooks(baseId: String) -> array<ref<SCPVariantOption>> {
    let variants: array<ref<SCPVariantOption>>;
    let prefix: String = SCPInventoryVariants.IconicLookPrefix() + SCPInventoryVariants.RecordNameOnly(baseId) + SCPInventoryVariants.PinnedSeparator();
    let cache = SCPVariantCache.Get();
    let names: array<String>;
    let i: Int32 = 0;
    // 1.7.7-test4: a modded iconic already wearing one of these looks (the Archdaemon wears Kerry's) lists it once, as
    // "Original" (core/SkinModdedLooks.reds .scpOwnLook) - the record stays for saves, the cell is not repeated.
    let ownLook: String = SCPModdedLooks.OwnLookOf(baseId);
    if IsDefined(cache) {
      names = cache.GetIconicLookNames();
    }
    while i < ArraySize(names) {
      if SCPInventoryVariants.BeginsWith(names[i], prefix) && StrCmp(names[i], ownLook) != 0 {
        let look: String = SCPInventoryVariants.PinnedAppearance(names[i]);
        let fromLabel: String = SCPInventoryVariants.LookFromLabel(names[i]);
        ArrayPush(variants, SCPVariantOption.Create(names[i],
          StrLen(fromLabel) > 0 ? fromLabel : SCPInventoryVariants.TidyLookName(look), 0));
      }
      i += 1;
    }
    if ArraySize(variants) == 0 {
      return variants;
    }
    SCPInventoryVariants.SortForDisplay(variants);
    ArrayInsert(variants, 0, SCPVariantOption.Create(baseId, "Original", 0));
    return variants;
  }

  // A look borrowed from an iconic (records made with scpLookFrom): named after that weapon, in the game's
  // own words for the player's language - "Archangel", not "Kerry". "" for every other record.
  public static func LookFromLabel(recordId: String) -> String {
    let from: String = TweakDBInterface.GetString(TDBID.Create(recordId + ".scpLookFrom"), "");
    if StrLen(from) == 0 {
      // 1.6.6: a plain look whose file name says nothing ("tw3") is named after the record that wears it
      // (core/SkinPatch25Records.reds: the Boar Carver). Not an iconic look, so no scpLookFrom.
      from = TweakDBInterface.GetString(TDBID.Create(recordId + ".scpLookNameFrom"), "");
      if StrLen(from) == 0 {
        return "";
      }
    }
    return SCPInventoryVariants.GetRecordDisplayName(from);
  }

  private static func DisplayKey(option: ref<SCPVariantOption>) -> String {
    let lower: String = StrLower(option.label);
    if SCPInventoryVariants.BeginsWith(lower, "default") {
      return "0" + lower;
    }
    return "1" + lower;
  }

  // 1.7.10-test10: two cells with the same name get told apart by their look. Both Pozhar Legendary looks are borrowed
  // from Items.Preset_Pozhar_Legendary (scpLookFrom), so both cells read "Pozhar x-MOD2" (Gary, 10 Dec). A look whose
  // name is the other's plus "_<word>" gets that word ("legendary_painted" next to "legendary": "... Painted"); two
  // unrelated looks each get their own tidied look name. The added word is English; LookLabel translates it
  // ("look.painted"). Only the cell label changes - record names, ids and saves are untouched.
  private static func DistinctLabels(variants: script_ref<array<ref<SCPVariantOption>>>) -> Void {
    let n: Int32 = ArraySize(Deref(variants));
    let i: Int32 = 0;
    while i < n {
      let j: Int32 = i + 1;
      while j < n {
        let a: ref<SCPVariantOption> = Deref(variants)[i];
        let b: ref<SCPVariantOption> = Deref(variants)[j];
        if Equals(a.label, b.label) {
          let la: String = SCPInventoryVariants.PinnedAppearance(a.id);
          let lb: String = SCPInventoryVariants.PinnedAppearance(b.id);
          if StrLen(la) > 0 && StrLen(lb) > 0 && !Equals(la, lb) {
            if SCPInventoryVariants.BeginsWith(lb, la + "_") {
              b.label = b.label + " " + SCPInventoryVariants.TidyLookName(StrMid(lb, StrLen(la) + 1, StrLen(lb) - StrLen(la) - 1));
            } else {
              if SCPInventoryVariants.BeginsWith(la, lb + "_") {
                a.label = a.label + " " + SCPInventoryVariants.TidyLookName(StrMid(la, StrLen(lb) + 1, StrLen(la) - StrLen(lb) - 1));
              } else {
                a.label = a.label + " " + SCPInventoryVariants.TidyLookName(la);
                b.label = b.label + " " + SCPInventoryVariants.TidyLookName(lb);
              }
            }
          }
        }
        j += 1;
      }
      i += 1;
    }
  }

  // Insertion sort: lists are a handful of entries.
  private static func SortForDisplay(variants: script_ref<array<ref<SCPVariantOption>>>) -> Void {
    SCPInventoryVariants.DistinctLabels(variants);
    let i: Int32 = 1;
    while i < ArraySize(Deref(variants)) {
      let current: ref<SCPVariantOption> = Deref(variants)[i];
      let key: String = SCPInventoryVariants.DisplayKey(current);
      let j: Int32 = i - 1;
      while j >= 0 && StrCmp(SCPInventoryVariants.DisplayKey(Deref(variants)[j]), key) > 0 {
        Deref(variants)[j + 1] = Deref(variants)[j];
        j -= 1;
      }
      Deref(variants)[j + 1] = current;
      i += 1;
    }
  }

  // Людяна назва родини зброї для заголовку попапу - тепер через
  // SCPVariantFamilyResolver.GetFamilyLabel замість старого GetVariantFamilyID.
  public static func GetModelLabel(baseId: String) -> String {
    let weaponTDBID: TweakDBID = TDBID.Create(SCPInventoryVariants.VanillaIdFor(baseId));
    return SCPInventoryVariants.PrettifyVariantSuffix(SCPVariantFamilyResolver.GetFamilyLabel(weaponTDBID));
  }

  // The name the inventory itself shows ("Razor", "Claw"). GetModelLabel only ever returns the family
  // token out of the record id, so a Razor came up as "Machete" and a Punk Knife as "Punk" (18 Sep).
  public static func GetItemDisplayName(itemId: ItemID) -> String {
    let record = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(itemId));
    if !IsDefined(record) {
      return "";
    }
    return GetLocalizedItemNameByCName(record.DisplayName());
  }

  // Same, from a record id rather than an owned item. Used by the scope picker's header, where
  // there is no ItemID to hand - the scope is a part of the weapon, not an inventory entry.
  public static func GetRecordDisplayName(recordId: String) -> String {
    let record = TweakDBInterface.GetItemRecord(TDBID.Create(recordId));
    if !IsDefined(record) {
      return recordId;
    }
    return GetLocalizedItemNameByCName(record.DisplayName());
  }

  // Поточний варіант - оскільки GetFamilyVariantsByTDBID завжди включає
  // саму зброю в руках (задокументовано в SCPVariantFamilyResolver), у типовому
  // випадку baseId вже присутній у списку варіантів, і саме він і є "поточним".
  // Виняток — крафтована зброя (Craftable_*), чий власний запис може не
  // потрапити в Preset_-родину; тоді пробуємо "_Default", інакше перший-ліпший.
  // The look the gun is wearing, only when it is certain: a gun made from one of our
  // pinned records. A vanilla gun's look was picked at random, so no cell claims it.
  private static func FindCurrentVariantID(baseId: String, variants: array<ref<SCPVariantOption>>) -> String {
    let i = 0;

    while i < ArraySize(variants) {
      if StrCmp(variants[i].id, baseId) == 0 {
        return baseId;
      }
      i += 1;
    }

    return "";
  }

  public static func GetCurrentVariantID(baseId: String) -> String {
    return SCPInventoryVariants.FindCurrentVariantID(baseId, SCPInventoryVariants.GetVariants(baseId));
  }

  public static func GetCurrentIconicVariantID(baseId: String) -> String {
    // an iconic with the bonus wears the look of its twin without it, which is the picker's cell
    if SCPInventoryVariants.BeginsWith(baseId, SCPInventoryVariants.IconicBonusPrefix()) {
      return SCPInventoryVariants.FindCurrentVariantID(SCPInventoryVariants.IconicBonusTwin(baseId), SCPInventoryVariants.GetIconicVariants(baseId));
    }
    return SCPInventoryVariants.FindCurrentVariantID(baseId, SCPInventoryVariants.GetIconicVariants(baseId));
  }

}

abstract class SCPAttachmentInspector {
  public static func IsPreservedScopeWeapon(baseId: String) -> Bool {
    let lowerBaseId = StrLower(baseId);
    return StrContains(lowerBaseId, "preset_grad_") || StrContains(lowerBaseId, "preset_nekomata_");
  }

  // 1.0.0 (Gary, 20 Sep): every attachment is carried across a swap now, not just the Grad's and
  // Nekomata's scopes - having to strip a scope and refit it just to change a skin was the last real
  // annoyance in the mod. The carrying itself is swap_engine.lua's move_preserved_attachments, which
  // had already been doing exactly this for those two snipers. Must stay in step with
  // PRESERVE_ALL_ATTACHMENTS in weapon_data.lua: this decides whether the button dims, that decides
  // whether the swap is allowed to run.
  public static func PreserveAllAttachments() -> Bool {
    return true;
  }

  public static func IsPreservedAttachment(baseId: String, slotId: TweakDBID, partId: ItemID) -> Bool {
    let slotName: String;
    let partName: String;

    if !ItemID.IsValid(partId) {
      return false;
    }

    if SCPAttachmentInspector.PreserveAllAttachments() {
      return true;
    }

    if !SCPAttachmentInspector.IsPreservedScopeWeapon(baseId) {
      return false;
    }

    if TDBID.IsValid(slotId) {
      slotName = StrLower(TDBID.ToStringDEBUG(slotId));
    } else {
      slotName = "";
    }

    partName = StrLower(TDBID.ToStringDEBUG(ItemID.GetTDBID(partId)));
    return StrContains(slotName, "scope") || StrContains(slotName, "weaponright") || StrContains(partName, "scope");
  }

  public static func IsBlockingSlot(slotId: TweakDBID) -> Bool {
    let slotName: String;

    if !TDBID.IsValid(slotId) {
      return false;
    }

    slotName = StrLower(TDBID.ToStringDEBUG(slotId));
    if StrContains(slotName, "weaponmod") {
      return false;
    }

    return StrContains(slotName, "scope") || StrContains(slotName, "muzzle") || StrContains(slotName, "silencer") || StrContains(slotName, "powermodule") || StrContains(slotName, "weaponright");
  }

  public static func IsBlockingPart(baseId: String, slotId: TweakDBID, partId: ItemID, partTags: array<CName>) -> Bool {
    let partName: String;

    if !ItemID.IsValid(partId) {
      return false;
    }

    if SCPAttachmentInspector.IsPreservedAttachment(baseId, slotId, partId) {
      return false;
    }

    partName = StrLower(TDBID.ToStringDEBUG(ItemID.GetTDBID(partId)));
    if !SCPAttachmentInspector.IsBlockingSlot(slotId) && !StrContains(partName, "scope") && !StrContains(partName, "muzzle") && !StrContains(partName, "silencer") {
      return false;
    }

    return ArrayContains(partTags, n"Retrievable") || StrContains(partName, "scope") || StrContains(partName, "muzzle") || StrContains(partName, "silencer");
  }

  public static func HasInstalledBlockingAttachments(baseId: String, itemData: InventoryItemData) -> Bool {
    let gi = GetGameInstance();
    let player: ref<PlayerPuppet>;
    let transactionSystem: wref<TransactionSystem>;
    let itemId = InventoryItemData.GetID(itemData);
    let weaponData: wref<gameItemData>;
    let attachments: array<ref<InventoryItemAttachments>>;
    let slotId: TweakDBID;
    let innerPart: InnerItemData;
    let innerPartID: ItemID;
    let partTags: array<CName>;
    let i = 0;

    if !ItemID.IsValid(itemId) {
      return false;
    }

    player = GetPlayer(gi);
    if !IsDefined(player) {
      return false;
    }

    transactionSystem = GameInstance.GetTransactionSystem(gi);
    if !IsDefined(transactionSystem) {
      return false;
    }

    weaponData = transactionSystem.GetItemData(player, itemId);
    if !IsDefined(weaponData) {
      return false;
    }

    attachments = InventoryItemData.GetAttachments(itemData);
    while i < ArraySize(attachments) {
      slotId = attachments[i].SlotID;
      if SCPAttachmentInspector.IsBlockingSlot(slotId) && weaponData.HasPartInSlot(slotId) {
        weaponData.GetItemPart(innerPart, slotId);
        innerPartID = InnerItemData.GetItemID(innerPart);
        if ItemID.IsValid(innerPartID) {
          partTags = InnerItemData.GetStaticData(innerPart).Tags();
          if SCPAttachmentInspector.IsBlockingPart(baseId, slotId, innerPartID, partTags) {
            return true;
          }
        }
      }
      i += 1;
    }

    return false;
  }
}

// TweakDB does not change while the game runs, so the expensive parts of finding a
// weapon's looks are done once: the list of our pinned records (one scan per session),
// and the finished look list for the weapon last asked about.
class SCPVariantCache extends ScriptableService {
  private let m_pinnedBuilt: Bool;
  private let m_gameKeys: array<Uint64>;      // 1.7.5: the game's own weapon records (SCPVanillaWeapons)
  private let m_gameKeysBuilt: Bool;

  // True for a weapon record the game itself has; false for another mod's (and Give 'Em Guns' copies).
  public func IsGameWeapon(id: TweakDBID) -> Bool {
    if !this.m_gameKeysBuilt {
      this.m_gameKeys = SCPVanillaWeapons.Keys();
      this.m_gameKeysBuilt = true;
    }
    return SCPVanillaWeapons.Has(this.m_gameKeys, id);
  }
  private let m_pinnedIds: array<TweakDBID>;
  private let m_pinnedNames: array<String>;
  private let m_iconicIds: array<TweakDBID>;
  private let m_iconicNames: array<String>;
  private let m_copiesSkipped: Int32;         // 1.7.10-test9: other mods' copies of our look records left out

  // How many other-mod copies of our look records the index left out (CET test line, 1.7.10-test9).
  public func CopiesSkipped() -> Int32 {
    if !this.m_pinnedBuilt {
      this.BuildPinnedIndex();
    }
    return this.m_copiesSkipped;
  }

  // CET test line only (1.7.10-test9 copies_test): forget the look index and every gun's look list, so the next
  // picker builds them again and sees records made since.
  public func ForgetLooks() -> Void {
    this.m_pinnedBuilt = false;
    this.m_hasLast = false;
    ArrayClear(this.m_keys);
    ArrayClear(this.m_keyIconic);
    ArrayClear(this.m_lists);
  }

  private let m_lastBaseId: String;
  private let m_lastIconic: Bool;
  private let m_lastVariants: array<ref<SCPVariantOption>>;
  private let m_hasLast: Bool;

  public static func Get() -> ref<SCPVariantCache> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPVariantCache") as SCPVariantCache;
  }

  private func BuildPinnedIndex() -> Void {
    let prefix: String = SCPInventoryVariants.PinnedPrefix();
    let seen: ref<SCPStrMap> = SCPStrMap.Create();
    let allWeaponRecords = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");

    let iconicPrefix: String = SCPInventoryVariants.IconicLookPrefix();

    ArrayClear(this.m_pinnedIds);
    ArrayClear(this.m_pinnedNames);
    ArrayClear(this.m_iconicIds);
    ArrayClear(this.m_iconicNames);
    this.m_copiesSkipped = 0;
    for record in allWeaponRecords {
      if IsDefined(record) {
        let recordID: TweakDBID = record.GetID();
        let name: String = SCPRecordNames.Of(recordID);
        if SCPInventoryVariants.BeginsWith(name, prefix) {
          if !SCPInventoryVariants.IsOtherModsCopy(name) {      // 1.7.10-test9: not Preem's (or anyone's) copies
            seen.Add(name);
            ArrayPush(this.m_pinnedIds, recordID);
            ArrayPush(this.m_pinnedNames, name);
          } else {
            this.m_copiesSkipped += 1;
          }
        } else {
          if SCPInventoryVariants.BeginsWith(name, iconicPrefix) {
            if !SCPInventoryVariants.IsOtherModsCopy(name) {
              seen.Add(name);
              ArrayPush(this.m_iconicIds, recordID);
              ArrayPush(this.m_iconicNames, name);
            } else {
              this.m_copiesSkipped += 1;
            }
          }
        }
      }
    }
    // Also check the shipped names directly in case GetRecords omits a valid custom record.
    for entry in SCPRecordNames.ShippedLooks() {
      let name: String = NameToString(entry);
      let id: TweakDBID = TDBID.Create(name);
      if !IsDefined(seen.Find(name)) && IsDefined(TweakDBInterface.GetRecord(id)) {
        if SCPInventoryVariants.BeginsWith(name, prefix) && !SCPInventoryVariants.IsOtherModsCopy(name) {
          ArrayPush(this.m_pinnedIds, id);
          ArrayPush(this.m_pinnedNames, name);
          seen.Add(name);
        } else {
          if SCPInventoryVariants.BeginsWith(name, iconicPrefix) && !SCPInventoryVariants.IsOtherModsCopy(name) {
            ArrayPush(this.m_iconicIds, id);
            ArrayPush(this.m_iconicNames, name);
            seen.Add(name);
          }
        }
      }
    }
    this.m_pinnedBuilt = true;
  }

  public func GetPinnedIds() -> array<TweakDBID> {
    if !this.m_pinnedBuilt {
      this.BuildPinnedIndex();
    }
    return this.m_pinnedIds;
  }

  public func GetPinnedNames() -> array<String> {
    if !this.m_pinnedBuilt {
      this.BuildPinnedIndex();
    }
    return this.m_pinnedNames;
  }

  // 1.7.8-test3: look records made on demand after the index was built (core/SkinOnDemandLooks.reds).
  public func AddMadeLooks(names: array<String>) -> Void {
    let resolver = SCPRecordNames.Get();
    if IsDefined(resolver) {
      resolver.AddMadeLooks(names);
    }
    if !this.m_pinnedBuilt {
      return;                       // the first build finds them itself
    }
    for n in names {
      if SCPInventoryVariants.BeginsWith(n, SCPInventoryVariants.PinnedPrefix()) {
        ArrayPush(this.m_pinnedIds, TDBID.Create(n));
        ArrayPush(this.m_pinnedNames, n);
      } else {
        if SCPInventoryVariants.BeginsWith(n, SCPInventoryVariants.IconicLookPrefix()) {
          ArrayPush(this.m_iconicIds, TDBID.Create(n));
          ArrayPush(this.m_iconicNames, n);
        }
      }
    }
  }

  // Items.SCPI_ records (iconic guns wearing another look), collected in the same scan.
  public func GetIconicLookIds() -> array<TweakDBID> {
    if !this.m_pinnedBuilt {
      this.BuildPinnedIndex();
    }
    return this.m_iconicIds;
  }

  public func GetIconicLookNames() -> array<String> {
    if !this.m_pinnedBuilt {
      this.BuildPinnedIndex();
    }
    return this.m_iconicNames;
  }

  private let m_iconProblemLogged: Bool;
  private let m_buttonLogged: Bool;

  // True the first time only.
  public func MarkIconProblemLogged() -> Bool {
    if this.m_iconProblemLogged {
      return false;
    }
    this.m_iconProblemLogged = true;
    return true;
  }

  // True the first time only. Used for the inventory button diagnosis file.
  // 1.7.5-test3: false only when our yaml did not load (TweakXL missing / too old / not running, or the r6\tweaks
  // files are gone). Checked on one record that ONLY r6\tweaks\skinchangerplus.yaml makes - counting all Items.SCP_
  // records would not do: the 2.5 looks (SkinPatch25Records.reds) are made by script and exist without the yaml.
  // On a working setup this record always exists, so the TweakXL note can never show there.
  public static func RecordsLoaded() -> Bool {
    return IsDefined(TweakDBInterface.GetRecord(t"Items.SCP_Preset_Ajax_Default__default"));
  }

  public func MarkButtonLogged() -> Bool {
    if this.m_buttonLogged {
      return false;
    }
    this.m_buttonLogged = true;
    return true;
  }

  private let m_scopeLogged: Bool;

  // True the first time only. Used for the scope diagnosis file.
  public func MarkScopeLogged() -> Bool {
    if this.m_scopeLogged {
      return false;
    }
    this.m_scopeLogged = true;
    return true;
  }

  // 1.5.0: one entry per gun, not just the last one. Working out a gun's looks scans every weapon record in the game
  // (SCPVariantFamilyResolver, ~10k records by name), and with a one-entry cache that ran again on EVERY switch to
  // another gun - the pause Gary felt when clicking a gun to equip it (and ilStunna64's "laggy weapons browsing").
  // Now each gun is scanned once per session.
  private let m_keys: array<String>;
  private let m_keyIconic: array<Bool>;
  private let m_lists: array<ref<SCPVariantList>>;

  public func HasVariants(baseId: String, iconic: Bool) -> Bool {
    let i: Int32 = 0;
    if this.m_hasLast && Equals(this.m_lastIconic, iconic) && StrCmp(this.m_lastBaseId, baseId) == 0 {
      return true;
    }
    while i < ArraySize(this.m_keys) {
      if Equals(this.m_keyIconic[i], iconic) && StrCmp(this.m_keys[i], baseId) == 0 {
        this.m_lastBaseId = baseId;
        this.m_lastIconic = iconic;
        this.m_lastVariants = this.m_lists[i].variants;
        this.m_hasLast = true;
        return true;
      }
      i += 1;
    }
    return false;
  }

  public func GetVariants() -> array<ref<SCPVariantOption>> {
    return this.m_lastVariants;
  }

  public func StoreVariants(baseId: String, iconic: Bool, variants: array<ref<SCPVariantOption>>) -> Void {
    let list: ref<SCPVariantList> = new SCPVariantList();
    this.m_lastBaseId = baseId;
    this.m_lastIconic = iconic;
    this.m_lastVariants = variants;
    this.m_hasLast = true;
    if ArraySize(this.m_keys) >= 300 {      // a bound, far above the guns one session touches
      ArrayClear(this.m_keys);
      ArrayClear(this.m_keyIconic);
      ArrayClear(this.m_lists);
    }
    list.variants = variants;
    ArrayPush(this.m_keys, baseId);
    ArrayPush(this.m_keyIconic, iconic);
    ArrayPush(this.m_lists, list);
    SCPExtras.Log("looks worked out for " + baseId + (iconic ? " (iconic)" : "") + " - " + IntToString(ArraySize(variants))
      + " looks, guns remembered " + IntToString(ArraySize(this.m_keys)));
  }
}

public class SCPVariantList extends IScriptable {
  public let variants: array<ref<SCPVariantOption>>;
}

class SCPSelectionService extends ScriptableService {
  // Preview hand-off. The game's weapon preview cannot open on top of our popup, so
  // the popup records where the player was, closes, and the inventory screen shows
  // the preview; when that closes, the picker reopens at the same look.
  private let m_itemModeController: wref<InventoryItemModeLogicController>;
  private let m_resumeIndex: Int32;
  private let m_resumePage: Int32;
  // Which cell the focus bar / mouse was on when the picker handed over to the 3D preview. Kept apart
  // from m_resumeIndex (the SELECTED look) so a preview of a look you are only hovering over does not
  // change what APPLY will put on the gun.
  private let m_resumeFocus: Int32;
  private let m_hasResume: Bool;

  public func SetItemModeController(controller: ref<InventoryItemModeLogicController>) -> Void {
    this.m_itemModeController = controller;
  }

  public func GetItemModeController() -> wref<InventoryItemModeLogicController> {
    return this.m_itemModeController;
  }

  public func SaveResume(index: Int32, page: Int32, focus: Int32) -> Void {
    this.m_resumeIndex = index;
    this.m_resumePage = page;
    this.m_resumeFocus = focus;
    this.m_hasResume = true;
  }

  public func HasResume() -> Bool {
    return this.m_hasResume;
  }

  public func GetResumeIndex() -> Int32 {
    return this.m_resumeIndex;
  }

  public func GetResumePage() -> Int32 {
    return this.m_resumePage;
  }

  public func GetResumeFocus() -> Int32 {
    return this.m_resumeFocus;
  }

  public func ClearResume() -> Void {
    this.m_hasResume = false;
  }

  // Which picker the preview hand-off must reopen: "" = the gun picker, otherwise the scope record the
  // scope picker was open for. Before this the preview always came back to the GUN picker, which is
  // why PREVIEW was hidden in scope mode until build 13.
  private let m_resumeScopeRecord: String;

  public func SetResumeScope(scopeRecordId: String) -> Void {
    this.m_resumeScopeRecord = scopeRecordId;
  }

  // The Krausser bonus button keeps the picker "open" (Gary, 2 Oct 2026: like TIER 5++ and the slots). The bonus is
  // a swap to another record, which needs the picker closed; this flag reopens it once the swap has finished
  // (SCPAfterSwap, last swap-finished signal), with the status line saying what happened.
  private let m_reopenStatus: String;
  // the picker that is open right now (set in its OnCreate, cleared in OnUninitialize)
  private let m_openPicker: wref<SCPInventoryPopup>;

  public func SetOpenPicker(popup: wref<SCPInventoryPopup>) -> Void {
    this.m_openPicker = popup;
  }

  public func GetOpenPicker() -> wref<SCPInventoryPopup> {
    return this.m_openPicker;
  }

  public func SetReopenAfterSwap(statusKey: String) -> Void {
    this.m_reopenStatus = statusKey;
  }

  public func ReopenStatusIs(statusKey: String) -> Bool {
    return Equals(this.m_reopenStatus, statusKey);
  }

  public func WantsReopenAfterSwap() -> Bool {
    return StrLen(this.m_reopenStatus) > 0;
  }

  public func TakeReopenStatus() -> String {
    let key: String = this.m_reopenStatus;
    this.m_reopenStatus = "";
    return key;
  }

  public func TakeResumeScope() -> String {
    let record: String = this.m_resumeScopeRecord;
    this.m_resumeScopeRecord = "";
    return record;
  }

  // The scope look the next character preview must fit to the gun it shows (see the
  // GarmentItemPreviewGameController wrap). Taken once, so a normal clothes preview is untouched.
  private let m_previewScopePart: String;

  public func SetPreviewScopePart(scopeRecordId: String) -> Void {
    this.m_previewScopePart = scopeRecordId;
  }

  public func TakePreviewScopePart() -> String {
    let record: String = this.m_previewScopePart;
    this.m_previewScopePart = "";
    return record;
  }

  // The gun record that preview is for - build 19 gives it to the puppet itself (see the wrap).
  private let m_previewGun: String;

  public func SetPreviewGun(weaponRecordId: String) -> Void {
    this.m_previewGun = weaponRecordId;
  }

  public func GetPreviewGun() -> String {
    return this.m_previewGun;
  }

  private let m_itemKey: String;
  private let m_baseId: String;
  private let m_modelLabel: String;
  // The weapon's real, localized name ("Razor", "Claw"). m_modelLabel is only the family token pulled
  // out of the record id (Preset_Machete_Default -> "Machete"), which is not what the item is called.
  private let m_itemName: String;
  private let m_isSupported: Bool;
  private let m_isIconic: Bool;
  private let m_hasVariants: Bool;
  private let m_hasBlockingAttachments: Bool;
  private let m_isCrafted: Bool;
  private let m_currentVariantId: String;
  // The scope fitted to this weapon right now, "" for none. Kept apart from everything above
  // because it changes WITHOUT the weapon changing - fitting a scope leaves the same item.
  private let m_scopeRecordId: String;
  private let m_scopeLook: String;
  // The record exactly as fitted, before it is mapped back to a vanilla model, and whether it came
  // from another scope mod. Both only matter for being honest with the player and for diagnosis.
  private let m_rawScopeRecordId: String;
  private let m_scopeIsForeign: Bool;
  // Which hook last set the selection. Diagnosis only - if the wrong gun is still being picked up,
  // this says which call did it instead of another round of guessing.
  private let m_selectionSource: String;

  public static func Get() -> ref<SCPSelectionService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPSelectionService") as SCPSelectionService;
  }

  public func Clear() -> Void {
    this.m_itemKey = "";
    this.m_baseId = "";
    this.m_modelLabel = "";
    this.m_itemName = "";
    this.m_isSupported = false;
    this.m_isIconic = false;
    this.m_hasVariants = false;
    this.m_hasBlockingAttachments = false;
    this.m_isCrafted = false;
    this.m_currentVariantId = "";
    this.m_scopeRecordId = "";
    this.m_scopeLook = "";
    this.m_rawScopeRecordId = "";
    this.m_scopeIsForeign = false;
  }

  public func CaptureSelection(itemData: InventoryItemData) -> Void {
    this.CaptureSelectionFrom(itemData, "click", true);
  }

  // force = false means "only if we do not already have a weapon". The list-refresh hooks pass
  // false; a real click or an equip passes true.
  //
  // Gary, 23 Sep: with a gun selected, hovering over any other gun in the inventory made the picker
  // open on the HOVERED gun instead. The refresh hooks (UpdateAvailableItems, RefreshAvailableItems,
  // SetEquipmentArea) fire while the cursor moves over the list and were overwriting the selection
  // with whatever the chooser was pointing at. What the player clicked should win; moving the mouse
  // should change nothing.
  public func CaptureSelectionFrom(itemData: InventoryItemData, source: String, force: Bool) -> Void {
    let itemId = InventoryItemData.GetID(itemData);
    let itemKey: String;
    let variants: array<ref<SCPVariantOption>>;

    // Keep the last good selection instead of clearing it.
    //
    // Gary, 23 Sep: "why does the skin changer dim out when you're selecting the filter - if the gun
    // has a skin it should always be visible". He is right. Clicking one of the inventory's own
    // weapon-type filters rebuilds the item list, and for a moment the chooser hands us an invalid
    // item - so the selection was wiped and the button went dead even though the same gun was still
    // sitting there selected.
    //
    // The trade-off, stated plainly: the button now acts on the last weapon that WAS valid, so if
    // the player moves to something that is not a weapon at all the button still points at the gun
    // before it. That is much better than a button that dies whenever the list is touched, and the
    // popup re-reads the weapon when it opens anyway.
    if !ItemID.IsValid(itemId) {
      return;
    }

    // Only an EQUIPPED item can be the selection. Gary's rule, 23 Sep: "it should be the gun that's
    // equipped to the character". The force/no-force split alone was not enough - he reported that
    // hovering over guns in the backpack still moved the picker, and that clicking a mod or an
    // attachment made the scope button vanish, because anything the inventory handed us was taken
    // as the new selection. A mod, an attachment and a gun sitting in your backpack are all "not
    // equipped", so this one test covers all three.
    //
    // It does not break equipping from the list: at click time the gun is not equipped yet and is
    // ignored, then OnItemChooserItemChanged fires once the slot really holds it and that one is
    // accepted. That is the same event the empty-slot fix relies on (Gary's Saratoga bug, 21 Sep).
    // 1.7.8-test8: the flag is a copy made when the tile was built; a gun our own swap made (equipped after its tile
    // data was copied) could read "not equipped" and the button stayed on the other gun. The equipment data decides.
    if !InventoryItemData.IsEquipped(itemData) && !SCPSelectionService.LiveEquipped(itemId) {
      return;
    }

    itemKey = ToString(ItemID.GetCombinedHash(itemId));
    let isSameWeapon: Bool = StrLen(itemKey) > 0 && StrCmp(this.m_itemKey, itemKey) == 0;

    // A refresh may not change WHICH weapon is selected - only a click or a real equip may.
    if !force && !isSameWeapon && this.HasSelection() {
      return;
    }

    // The scope is re-read on EVERY call for the weapon we are already on, force or not.
    //
    // This ordering is the whole of Gary's 23 Sep bug: "when I selected the add-vantage scope and
    // selected a skin it changed the scope to the CQO scope". Fitting a different scope does not
    // change the weapon's ItemID, so the guard above used to return before this ran and the picker
    // kept offering the looks of the scope that was on the gun BEFORE - then applied one of them,
    // replacing his Add-Vantage with the model it still had in mind.
    this.m_rawScopeRecordId = SCPScopeInspector.RawFittedScopeRecord(itemData);
    this.m_scopeRecordId = SCPScopeInspector.FittedScopeRecord(itemData);
    this.m_scopeLook = SCPScopeInspector.FittedScopeLook(itemData);
    this.m_scopeIsForeign = SCPScopeCatalogue.IsForeignScopeRecord(this.m_rawScopeRecordId);

    if isSameWeapon {
      return;
    }

    this.m_selectionSource = source;
    this.m_itemKey = itemKey;
    this.m_itemId = itemId;
    // 1.7.5: a Give 'Em Guns copy ("GiveEmGuns.Items.X", made by CET) may not resolve by name - SCPModdedLooks finds it
    this.m_baseId = SCPModdedLooks.RecordName(ItemID.GetTDBID(itemId));
    this.m_modelLabel = SCPInventoryVariants.GetModelLabel(this.m_baseId);
    this.m_itemName = SCPInventoryVariants.GetItemDisplayName(itemId);
    this.m_isIconic = SCPVariantFamilyResolver.IsIconicWeapon(ItemID.GetTDBID(itemId));
    // 1.7.5: Give 'Em Guns strips IconicWeapon from its copy of an iconic modded gun; it still gets that gun's looks
    let gegOrigin: String = SCPModdedLooks.GegOrigin(this.m_baseId);
    if !this.m_isIconic && StrLen(gegOrigin) > 0 && SCPInventoryVariants.RecordExists(gegOrigin) {
      this.m_isIconic = SCPVariantFamilyResolver.IsIconicWeapon(TDBID.Create(gegOrigin));
    }
    if this.m_isIconic {
      variants = SCPInventoryVariants.GetIconicVariants(this.m_baseId);
    } else {
      variants = SCPInventoryVariants.GetVariants(this.m_baseId);
    }
    // * Iconic зброя: кнопку завжди показуємо — попап пояснює ситуацію і пропонує розблокування.
    this.m_isSupported = this.m_isIconic || ArraySize(variants) > 0;
    // Whether this weapon has anything to CHOOSE BETWEEN. One entry means the only option is the look
    // it already wears, so opening a picker on it is a dead end - 8 melee weapons (hammer, crowbar,
    // tanto...) and every iconic are in that position. They get a one-line popup instead (Gary, 18 Sep).
    this.m_hasVariants = ArraySize(variants) > 1;
    this.m_isCrafted = SCPInventoryVariants.IsCraftableBaseID(this.m_baseId);
    if this.m_isIconic {
      this.m_currentVariantId = SCPInventoryVariants.GetCurrentIconicVariantID(this.m_baseId);
    } else {
      this.m_currentVariantId = SCPInventoryVariants.GetCurrentVariantID(this.m_baseId);
    }
    this.m_hasBlockingAttachments = this.m_isSupported && SCPAttachmentInspector.HasInstalledBlockingAttachments(this.m_baseId, itemData);
  }

  public func HasSelection() -> Bool {
    return StrLen(this.m_itemKey) > 0;
  }

  public func IsSupported() -> Bool {
    return this.m_isSupported;
  }

  // True when this weapon has at least one other look to choose from.
  public func HasVariantOptions() -> Bool {
    return this.m_hasVariants;
  }

  public func IsIconic() -> Bool {
    return this.m_isIconic;
  }

  public func GetItemKey() -> String {
    return this.m_itemKey;
  }

  // The look the selected gun is wearing, as the game reports it (TransactionSystem.GetItemAppearance),
  // "" if it does not say. Needed for a gun the game gave a random look: the Krausser bonus button must
  // keep THAT look (Gary, 29 Sep). Not proven for a gun that is not in V's hands - see the bonus log.
  private let m_itemId: ItemID;

  // The selected gun itself - the gameplay-extras buttons act on it (core/GameplayExtras.reds).
  public func GetItemId() -> ItemID {
    return this.m_itemId;
  }

  public func GetWornLook() -> String {
    let game: GameInstance = GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(game);
    let ts: ref<TransactionSystem> = GameInstance.GetTransactionSystem(game);
    if !IsDefined(player) || !IsDefined(ts) || !ItemID.IsValid(this.m_itemId) {
      return "";
    }
    return NameToString(ts.GetItemAppearance(player, this.m_itemId));
  }

  public func GetBaseId() -> String {
    return this.m_baseId;
  }

  public func GetModelLabel() -> String {
    return this.m_modelLabel;
  }

  // What to put in the popup's title: the weapon's own name, falling back to the family token if the
  // record has no display name.
  public func GetDisplayName() -> String {
    if StrLen(this.m_itemName) > 0 {
      return this.m_itemName;
    }
    return this.m_modelLabel;
  }

  public func HasBlockingAttachments() -> Bool {
    return this.m_hasBlockingAttachments;
  }

  public func IsCrafted() -> Bool {
    return this.m_isCrafted;
  }

  public func GetCurrentVariantId() -> String {
    // Runtime finishes do not change the original weapon record or selection key.
    if ItemID.IsValid(this.m_itemId) {
      let runtime = SCPRuntimeWeaponSystem.Get();
      if IsDefined(runtime) && StrLen(runtime.LookName(this.m_itemId)) > 0 {
        return runtime.VariantName(this.m_itemId);
      };
    };
    return this.m_currentVariantId;
  }

  // "" when no scope is fitted, or when the fitted one is a modded scope we have no looks for.
  public func GetScopeRecordId() -> String {
    return this.m_scopeRecordId;
  }

  // The look the fitted scope is wearing, "" if it is still on whatever the game rolled.
  public func GetScopeLook() -> String {
    return this.m_scopeLook;
  }

  public func GetRawScopeRecordId() -> String {
    return this.m_rawScopeRecordId;
  }

  public func GetSelectionSource() -> String {
    return this.m_selectionSource;
  }

  // 1.7.8-test8: is this item in one of V's equipment slots right now (the game's equipment data, not a UI copy)?
  public static func LiveEquipped(itemId: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let data: ref<EquipmentSystemPlayerData>;
    if !IsDefined(player) || !ItemID.IsValid(itemId) {
      return false;
    }
    data = EquipmentSystem.GetData(player);
    return IsDefined(data) && data.IsEquipped(itemId);
  }

  // 1.7.8-test8 (Gary's test7: two Omahas, the scope change on the FIRST went to the SECOND - every scope command
  // carried the second gun's key, so the selection itself named it). One block per SKIN / SCOPE SKIN button press in
  // r6\storages\shared\SkinChangerPlus.selection.txt: both gun columns, which one the game has selected, and the gun
  // the button will act on. Started fresh each game session.
  private let m_selectionLogStarted: Bool;

  public func LogButtonSelection(text: String) -> Void {
    let fs = SCPStorageService.Get();
    let storage: ref<SCPStorage>;
    let file: ref<SCPStorageFile>;
    if !IsDefined(fs) {
      return;
    }
    storage = fs.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.selection.txt");
    if !IsDefined(file) {
      return;
    }
    file.WriteText(text + "\n", this.m_selectionLogStarted ? SCPStorageWriteMode.Append : SCPStorageWriteMode.Truncate);
    this.m_selectionLogStarted = true;
  }

  public func DescribeSelection() -> String {
    return this.m_baseId + " (key " + this.m_itemKey + ", from " + this.m_selectionSource + ")";
  }

  // The fitted scope came from another mod (Craft All Scope Variants and the like). We can still
  // offer it looks, but applying one converts it to the standard scope, so the picker says so.
  public func IsScopeForeign() -> Bool {
    return this.m_scopeIsForeign;
  }

  // Whether the scope button should be on screen at all. Melee weapons never reach this: they have
  // no scope slot, so FittedScopeRecord finds nothing and this is false.
  // Written out as separate statements rather than one `a && b` spread over two lines. The two-line
  // version compiled, but on Gary's game the button stayed hidden while the diagnosis file printed a
  // non-empty record and a look count well above 1 from the very same call - which those two
  // conditions cannot both produce. Not worth being clever in the one function that decides whether
  // the feature is visible at all.
  public func HasScopeOptions() -> Bool {
    if StrLen(this.m_scopeRecordId) == 0 {
      return false;
    }

    return SCPScopeCatalogue.LookCountFor(this.m_scopeRecordId) > 1;
  }
}

class SCPBridgeStateService extends ScriptableService {
  private let m_bridgeActive: Bool;
  private let m_pendingCommand: String;

  public static func Get() -> ref<SCPBridgeStateService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPBridgeStateService") as SCPBridgeStateService;
  }

  public func SetBridgeActive(active: Bool) -> Void {
    this.m_bridgeActive = active;
    if !active {
      this.m_pendingCommand = "";
    }
  }

  // One outstanding picker request at a time; no stale command file on game restart.
  public func QueueCommand(payload: String) -> Bool {
    if StrLen(payload) == 0 || StrLen(this.m_pendingCommand) > 0 {
      return false;
    }
    this.m_pendingCommand = payload;
    this.m_bridgeActive = true;
    return true;
  }

  public func TakeCommand() -> String {
    let payload: String = this.m_pendingCommand;
    this.m_pendingCommand = "";
    return payload;
  }

  public func IsBridgeActive() -> Bool {
    return this.m_bridgeActive;
  }

  // 1.7.5-test4 (TonitruiPerkon and GrimmurThingz, 5 Nov: greyed button fixed by reinstalling / updating Cyber Engine
  // Tweaks). Our Lua half (init.lua) calls SetCetRunning() once it can reach this service; every swap, look and
  // translation goes through it, so without it the button note says so instead of guessing.
  private let m_cetRunning: Bool;

  public func SetCetRunning() -> Void {
    this.m_cetRunning = true;
  }

  public func IsCetRunning() -> Bool {
    return this.m_cetRunning;
  }

  public static func CetRunning() -> Bool {
    let service = SCPBridgeStateService.Get();
    return IsDefined(service) && service.IsCetRunning();
  }

  // Called from Lua once a swap has finished: straight after a scope swap, and 0.3 s / 1 s after a gun
  // skin swap (the new gun equips asynchronously). The inventory reacted to each swap WHILE it was
  // happening - scope detached, or new gun not yet wearing the moved scope - so it cached "no scope":
  // the Scope Skin button hid itself and the attachment tile kept the old scope until the menu was
  // reopened (Gary, 24 Sep, builds 12 and 13). Re-reading now puts both right.
  // ---- Scope preview (build 23), called from Lua: see InventoryItemModeLogicController.
  // SCPShowScopePreviewItem. The flag tells Lua when to delete the temporary preview items.
  private let m_scopePreviewOpen: Bool;

  public func SetScopePreviewOpen(open: Bool) -> Void {
    this.m_scopePreviewOpen = open;
  }

  public func IsScopePreviewOpen() -> Bool {
    return this.m_scopePreviewOpen;
  }

  public func ShowScopePreview(gun: ItemID, label: String) -> Void {
    let itemMode = this.ItemMode();
    if IsDefined(itemMode) && !itemMode.SCPShowScopePreviewItem(gun, label) {
      itemMode.SCPReopenPicker();
    }
  }

  // 1.7.10-test2 COLOURS tab PREVIEW and the CET colour probes (ColourPreview.reds, colour_preview.lua)
  public func ShowColourPreview(gun: ItemID, label: String, inspect: Bool, reopen: Bool) -> Bool {
    let itemMode = this.ItemMode();
    return IsDefined(itemMode) && itemMode.SCPShowColourPreview(gun, label, inspect, reopen);
  }

  public func HasItemMode() -> Bool {
    return IsDefined(this.ItemMode());
  }

  public func ScopePreviewFailed() -> Void {
    let itemMode = this.ItemMode();
    if IsDefined(itemMode) {
      itemMode.SCPReopenPicker();
    }
  }

  private func ItemMode() -> wref<InventoryItemModeLogicController> {
    let selection = SCPSelectionService.Get();
    let none: wref<InventoryItemModeLogicController>;
    return IsDefined(selection) ? selection.GetItemModeController() : none;
  }

  public func NotifySwapFinished() -> Void {
    let selection = SCPSelectionService.Get();
    let itemMode: wref<InventoryItemModeLogicController>;
    if IsDefined(selection) {
      itemMode = selection.GetItemModeController();
    }
    if IsDefined(itemMode) {
      itemMode.SCPAfterSwap();
    }
  }

  // ---- UNDO SKIN / REDO SKIN counts (1.5.0). Lua keeps the looks (record + seed); after each swap it reports
  // how many undo / redo steps the gun has. The swap makes a new gun, so the counts wait here until
  // SCPAfterSwap has moved the selection onto it, then are filed under that gun's key (CommitSkinHistory).
  private let m_histPending: Int32;      // swap-finished signals still to come for the reported counts
  private let m_histPendingUndo: Int32;
  private let m_histPendingRedo: Int32;
  private let m_histKeys: array<String>;
  private let m_histUndo: array<Int32>;
  private let m_histRedo: array<Int32>;

  public func SetSkinHistory(undo: Int32, redo: Int32) -> Void {
    this.m_histPending = 2;              // Lua sends swap-finished twice after a gun swap (0.3 s, 1 s)
    this.m_histPendingUndo = undo;
    this.m_histPendingRedo = redo;
  }

  public func CommitSkinHistory() -> Void {
    let selection = SCPSelectionService.Get();
    let key: String;
    let i: Int32;
    if this.m_histPending <= 0 || !IsDefined(selection) || !selection.HasSelection() {
      return;
    }
    // filed at BOTH signals: at 0.3 s the new gun may not be equipped yet (selection still on the old one)
    this.m_histPending -= 1;
    key = selection.GetItemKey();
    i = ArrayFindFirst(this.m_histKeys, key);
    if i < 0 {
      ArrayPush(this.m_histKeys, key);
      ArrayPush(this.m_histUndo, this.m_histPendingUndo);
      ArrayPush(this.m_histRedo, this.m_histPendingRedo);
    } else {
      this.m_histUndo[i] = this.m_histPendingUndo;
      this.m_histRedo[i] = this.m_histPendingRedo;
    }
  }

  public func SkinUndoCount(key: String) -> Int32 {
    let i: Int32 = ArrayFindFirst(this.m_histKeys, key);
    return i < 0 ? 0 : this.m_histUndo[i];
  }

  public func SkinRedoCount(key: String) -> Int32 {
    let i: Int32 = ArrayFindFirst(this.m_histKeys, key);
    return i < 0 ? 0 : this.m_histRedo[i];
  }

  // Lua could not undo / redo (nothing left, or the swap failed): no swap-finished signal will come, so the open
  // picker must be told directly or it would wait forever.
  public func SkinStepFailed(message: String) -> Void {
    let selection = SCPSelectionService.Get();
    let open: wref<SCPInventoryPopup>;
    this.CommitSkinHistory();       // same gun - its counts are current
    this.m_histPending = 0;
    if IsDefined(selection) {
      selection.TakeReopenStatus();
      open = selection.GetOpenPicker();
    }
    if IsDefined(open) {
      open.SCPSkinStepFailed();
    }
  }
}

class SCPStorageService extends ScriptableService {
  private let m_storage: ref<SCPStorage>;
  private let m_settingsRead: Bool;      // SkinsOnly(), below
  private let m_skinsOnly: Bool;

  public static func Get() -> ref<SCPStorageService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPStorageService") as SCPStorageService;
  }

  private func OnLoad() {
    this.m_storage = new SCPStorage();
  }

  public func GetStorage() -> ref<SCPStorage> {
    if !IsDefined(this.m_storage) {
      this.m_storage = new SCPStorage();
    }

    return this.m_storage;
  }

  // 1.6.6 "SKINS ONLY" (the picker's button that hides the GUN UPGRADES and ATTACHMENTS rows). Remembered in
  // r6\storages\shared\SkinChangerPlus.settings.txt - the shared storage the mod already writes its
  // diagnosis files to - so the choice holds for every save, across restarts. Read once
  // per session, kept here (a ScriptableService lives as long as the game) for every later picker.
  public func SkinsOnly() -> Bool {
    let storage: ref<SCPStorage>;
    let file: ref<SCPStorageFile>;
    if !this.m_settingsRead {
      this.m_settingsRead = true;
      storage = this.GetStorage();
      if IsDefined(storage) {
        file = storage.GetFile("SkinChangerPlus.settings.txt");
        if IsDefined(file) {
          this.m_skinsOnly = StrContains(file.ReadAsText(), "skins_only=1");
        }
      }
    }
    return this.m_skinsOnly;
  }

  public func SetSkinsOnly(on: Bool) -> Void {
    let storage: ref<SCPStorage> = this.GetStorage();
    let file: ref<SCPStorageFile>;
    this.m_skinsOnly = on;
    this.m_settingsRead = true;
    if IsDefined(storage) {
      file = storage.GetFile("SkinChangerPlus.settings.txt");
      if IsDefined(file) {
        file.WriteText("skins_only=" + (on ? "1" : "0") + "\n", SCPStorageWriteMode.Truncate);
      }
    }
  }
}

abstract class SCPPreviewLog {
  public static func Write(text: String) -> Void {
    let service = SCPStorageService.Get();
    let storage: ref<SCPStorage>;
    let file: ref<SCPStorageFile>;
    if !IsDefined(service) {
      return;
    }
    storage = service.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.preview.txt");
    if IsDefined(file) {
      file.WriteText(text, SCPStorageWriteMode.Truncate);
    }
  }
}

abstract class SCPCommandBridge {
  public static func QueueSwap(itemKey: String, baseId: String, variantId: String, seed: Int32) -> Bool {
    return SCPCommandBridge.Write("swap|" + itemKey + "|" + baseId + "|" + variantId + "|" + ToString(seed));
  }

  // RESTORE DEFAULT's original look: a game seed is a full Uint32 (an Int32 would turn big ones negative).
  public static func QueueSwapSeed(itemKey: String, baseId: String, variantId: String, seed: Uint32) -> Bool {
    return SCPCommandBridge.Write("swap|" + itemKey + "|" + baseId + "|" + variantId + "|" + ToString(seed));
  }

  // UNDO SKIN: puts the gun's previous look back, seed and all (Lua keeps the last 6 per gun).
  public static func QueueBack(itemKey: String, baseId: String) -> Bool {
    return SCPCommandBridge.Write("back|" + itemKey + "|" + baseId + "||");
  }

  // REDO SKIN: the look UNDO SKIN took off.
  public static func QueueForward(itemKey: String, baseId: String) -> Bool {
    return SCPCommandBridge.Write("forward|" + itemKey + "|" + baseId + "||");
  }

  // Re-skins the scope fitted to this weapon. The fifth field is the look's display name rather
  // than a seed: scopes have no seed to pin (visualTags does it), and lua has no catalogue to look
  // a pretty name up in, so the name travels with the command for the status line.
  public static func QueueScopeSwap(itemKey: String, baseId: String, scopeVariantId: String, lookLabel: String) -> Bool {
    return SCPCommandBridge.Write("scope|" + itemKey + "|" + baseId + "|" + scopeVariantId + "|" + lookLabel);
  }

  // ATTACHMENT TIER 5 (direction "up") / RESTORE DEFAULT's attachment half ("down") - 1.6.0. Lua swaps the parts in
  // the gun's scope and muzzle slots (swap_engine.lua attachment_tier) and reports the counts to SCPExtrasSystem.
  // direction "up" / "down", kind "scope" / "muzzle" (one button each)
  public static func QueuePartsTier(itemKey: String, baseId: String, direction: String, kind: String) -> Bool {
    return SCPCommandBridge.Write("parts|" + itemKey + "|" + baseId + "|" + direction + "|" + kind);
  }

  // 1.7.9-test7: paint the gun with a Custom Weapon Colours preset (the name goes last: Lua joins the rest back
  // together, so a "|" in a preset name is kept).
  public static func QueueColourPreset(itemKey: String, baseId: String, presetName: String) -> Bool {
    return SCPCommandBridge.Write("colourpreset|" + itemKey + "|" + baseId + "|" + presetName);
  }

  // 1.7.10-test2: PREVIEW on a COLOURS cell - Lua makes a temporary copy of the gun, paints the copy with the preset
  // and shows it (colour_preview.lua); the real gun is not touched. The name goes last (it may hold "|").
  public static func QueueColourPreview(itemKey: String, baseId: String, presetName: String) -> Bool {
    return SCPCommandBridge.Write("previewcolour|" + itemKey + "|" + baseId + "|" + presetName);
  }

  // Asks Lua to make a temporary gun wearing this scope look and show it (build 23).
  public static func QueueScopePreview(itemKey: String, baseId: String, scopeVariantId: String, lookLabel: String) -> Bool {
    return SCPCommandBridge.Write("previewscope|" + itemKey + "|" + baseId + "|" + scopeVariantId + "|" + lookLabel);
  }

  private static func Write(payload: String) -> Bool {
    let service = SCPBridgeStateService.Get();
    return IsDefined(service) && service.QueueCommand(payload);
  }
}

// Хуки на нативний інвентар: кнопка "Weapon Skin", синхронізація
// вибору предмета. Створення попапів (SCPInventoryPopup/
// SCPMessagePopup) відбувається тут, але самі класи цих попапів
// тепер визначені в UI/SkinSwapperMenu.reds — виклик `new
// SCPInventoryPopup()` працює без додаткового import, бо це наш
// власний клас у тому самому глобальному просторі redscript.

@addField(gameuiInventoryGameController)
private let scpSkinButton: ref<SimpleButton>;

@addField(gameuiInventoryGameController)
private let scpSkinButtonHolder: wref<inkCanvas>;

// Sits left of the button and only appears when the button is dimmed, so the reason is on screen
// before you click rather than in a popup after (Gary's call, 18 Sep).
@addField(gameuiInventoryGameController)
private let scpSkinButtonNote: ref<inkText>;

// "Scope Skin". Only on screen when the weapon has a scope fitted that we have looks for, which is
// never for melee. Sits immediately right of the skin button; see the comment where it is built.
@addField(gameuiInventoryGameController)
private let scpScopeButton: ref<SimpleButton>;

// The button belongs on the weapon screen only. It is parented to the whole inventory screen (where
// s1sp's original put it - that position is proven), and nothing hid it again when the player backed
// out, so it floated over the main inventory page (Gary, 21 Sep: "it looks messy"). The inventory
// switches between its main page and the item screen through SwapMode; follow that.
@addField(gameuiInventoryGameController)
private let scpInItemMode: Bool;

@wrapMethod(gameuiInventoryGameController)
private final func SwapMode(mode: InventoryModes) -> Void {
  wrappedMethod(mode);
  this.scpInItemMode = Equals(mode, InventoryModes.Item);
  this.SCPApplySkinButtonVisibility();
  // first visit to an item screen this launch: put our scope looks into lists other mods widened at runtime
  if this.scpInItemMode {
    let fitting = SCPScopeFittingRuntime.Get();
    if IsDefined(fitting) {
      fitting.RunOnce();
    }
  }
}

// 1.7.3 (DuxBarbarorum, 29 Oct: a dead "Skin Changer+" button in the wardrobe outfit menu). The item screen is the
// same InventoryModes.Item for EVERY slot of the paper doll - weapons, clothes, the Outfit slot (wardrobe sets,
// inventoryItemMode.swift UpdateOutfitWardrobe) and cyberware - so "item mode" alone showed the button on all of
// them. It only works on guns and melee weapons: show it only while the item screen is on the Weapon area.
@addField(gameuiInventoryGameController)
private let scpWeaponArea: Bool;

@addMethod(gameuiInventoryGameController)
public final func SCPSetWeaponArea(isWeapon: Bool) -> Void {
  this.scpWeaponArea = isWeapon;
  this.SCPApplySkinButtonVisibility();
}

// Set before the screen switches (SwapMode runs inside OpenItemMode), so the button never flashes on a clothing or
// outfit screen with the value from the last weapon visit.
@wrapMethod(gameuiInventoryGameController)
public final func OpenItemMode(displayData: InventoryItemDisplayData) -> Void {
  this.scpWeaponArea = Equals(displayData.m_equipmentArea, gamedataEquipmentArea.Weapon);
  wrappedMethod(displayData);
}

@addMethod(gameuiInventoryGameController)
private final func SCPApplySkinButtonVisibility() -> Void {
  if IsDefined(this.scpSkinButtonHolder) {
    this.scpSkinButtonHolder.SetVisible(this.scpInItemMode && this.scpWeaponArea);
  }
}

@addMethod(gameuiInventoryGameController)
public final func SCPEnsureSkinButton() -> Void {
  let root: wref<inkCompoundWidget>;
  let holder: ref<inkCanvas>;
  let button: ref<SimpleButton>;

  if IsDefined(this.scpSkinButton) {
    return;
  }

  root = this.GetRootCompoundWidget();
  if !IsDefined(root) {
    // Log the failure too, not just the success: before 0.8.7 this returned silently and the
    // diagnosis file was never written, which told us nothing about why the button was missing.
    this.SCPLogButtonOnce(root, null, null);
    return;
  }

  holder = new inkCanvas();
  holder.SetName(n"SCPSkinButtonHolder");
  holder.SetAnchor(inkEAnchor.TopLeft);
  holder.SetAnchorPoint(Vector2(0.0, 0.0));
  // Same spot the original mod uses. Moving it down to 330 covered the inventory's
  // own buttons (disassemble, drop) - reported in testing on 15 Sep. If both mods
  // are installed the two buttons overlap, so test with only one of them enabled.
  holder.SetMargin(inkMargin(56.0, 248.0, 0.0, 0.0));
  // The button sits at x=340 inside the holder, so the holder has to be wide enough for it;
  // at 360 wide the label ran into the edge of the box (reported 17 Sep).
  // Wide enough for the button (x 340..700) AND the note that sits to its right.
  holder.SetSize(Vector2(1240.0, 80.0));
  holder.SetInteractive(false);
  holder.Reparent(root);

  button = SimpleButton.Create();
  button.SetName(n"SCPSkinButton");
  button.SetText(SCPLocalization.Text("button.weapon_skin"));
  button.SetWidth(360.0);
  button.GetRootWidget().SetSize(Vector2(360.0, 64.0));
  SCPLocalization.FitButton(button, "button.weapon_skin", 50);
  button.RegisterToCallback(n"OnBtnClick", this, n"OnSCPSkinButtonClick");
  // The button and its note live in a row, so the note is always a fixed gap from the button's right
  // edge whatever the button's real width turns out to be. Three attempts at positioning the note by
  // hand all missed (far left, on top of the inventory's own "WEAPON" heading, then far right), which
  // is what happens when you guess at coordinates instead of letting layout do it. The row carries the
  // x=340 offset the button used to set on itself.
  let buttonRow = new inkHorizontalPanel();
  buttonRow.SetName(n"SCPSkinButtonRow");
  buttonRow.SetFitToContent(true);
  buttonRow.SetAnchor(inkEAnchor.TopLeft);
  buttonRow.SetChildMargin(inkMargin(0.0, 0.0, 26.0, 0.0));
  // 183 lines the button's box up with the WEAPON heading below it. 340 was s1sp's value and sat it
  // 78 px (157 units - the screen is 3840 units across at 1080p) to the right of the heading; measured
  // on Gary's full-size screenshot, 21 Sep ("why is the button not aligned with the weapon text").
  buttonRow.SetTranslation(183.0, 0.0);
  buttonRow.Reparent(holder);
  button.Reparent(buttonRow, this);

  // The scope button goes BEFORE the note in the row, so the row reads
  //   [Skin Changer+] [Scope Skin] [* No variations]
  // and the two buttons are always touching. Putting the note between them was tried on paper and
  // rejected by Gary (23 Sep): on a gun with no variations the note would shove the scope button
  // right and leave a hole in the middle of the row. The note trailing off the end is the lesser
  // evil - both note strings start with "*", so they read as a footnote to the row rather than a
  // label on whatever button happens to sit next to them.
  let scopeButton: ref<SimpleButton> = SimpleButton.Create();
  scopeButton.SetName(n"SCPScopeButton");
  scopeButton.SetText(SCPLocalization.Text("button.scope_skin"));
  // 280, not the skin button's 360. "SCOPE SKIN" is three characters shorter than "SKIN CHANGER+",
  // so at a matched width it sat in a box with an obvious gap either side of the text (Gary's
  // screenshot, 23 Sep). Sized to its own label rather than to its neighbour.
  scopeButton.SetWidth(280.0);
  scopeButton.GetRootWidget().SetSize(Vector2(280.0, 64.0));
  SCPLocalization.FitButton(scopeButton, "button.scope_skin", 50);
  scopeButton.RegisterToCallback(n"OnBtnClick", this, n"OnSCPScopeButtonClick");
  scopeButton.Reparent(buttonRow, this);
  // Without this the row keeps the button's 360 px even while it is hidden, so a gun with no scope
  // would leave a 360 px hole where the note used to sit.
  scopeButton.GetRootWidget().SetAffectsLayoutWhenHidden(false);
  scopeButton.GetRootWidget().SetVisible(false);

  let note = new inkText();
  note.SetName(n"SCPSkinButtonNote");
  note.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
  note.SetFontStyle(n"Medium");
  note.SetFontSize(28);
  note.SetFitToContent(true);
  note.SetTintColor(new HDRColor(0.62, 0.62, 0.62, 1.0));
  // Vertically centred against the button and 26 px to its right, handled by the row above. NOT below
  // the button: that is where the inventory's own "WEAPON" heading sits, which is why an earlier
  // attempt read as if the note belonged to it.
  note.SetVAlign(inkEVerticalAlign.Center);
  note.SetText("");
  note.SetVisible(false);
  // Same reason as the scope button: a hidden note must take no room, or the row is padded out by a
  // note nobody can see.
  note.SetAffectsLayoutWhenHidden(false);
  note.Reparent(buttonRow);

  this.scpSkinButton = button;
  this.scpScopeButton = scopeButton;
  this.scpSkinButtonHolder = holder;
  this.scpSkinButtonNote = note;
  this.SCPApplySkinButtonVisibility();
  this.SCPLogButtonOnce(root, holder, button);
}

// Writes r6\storages\shared\SkinChangerPlus.button.txt once per session: where the button was put and
// what the inventory root looks like. Added 17 Sep because with More Weapon Filters installed the button
// is not visible at all, while the scripts compile and the popup still works.
@addMethod(gameuiInventoryGameController)
private final func SCPLogButtonOnce(root: wref<inkCompoundWidget>, holder: ref<inkCanvas>, button: ref<SimpleButton>) -> Void {
  let cache = SCPVariantCache.Get();
  let service = SCPStorageService.Get();
  let storage: ref<SCPStorage>;
  let file: ref<SCPStorageFile>;
  let text: String;

  if !IsDefined(cache) || !cache.MarkButtonLogged() || !IsDefined(service) {
    return;
  }
  storage = service.GetStorage();
  if !IsDefined(storage) {
    return;
  }
  text = "root defined: " + ToString(IsDefined(root));
  if IsDefined(root) {
    text += "\nroot name: " + NameToString(root.GetName());
    text += "\nroot children: " + ToString(root.GetNumChildren());
    text += "\nroot size: " + ToString(root.GetSize());
  }
  text += "\nholder defined: " + ToString(IsDefined(holder));
  if IsDefined(holder) {
    text += "\nholder margin: 56, 248  size: " + ToString(holder.GetSize());
    text += "\nholder visible: " + ToString(holder.IsVisible());
  }
  text += "\nbutton defined: " + ToString(IsDefined(button));
  if IsDefined(button) && IsDefined(button.GetRootWidget()) {
    text += "\nbutton visible: " + ToString(button.GetRootWidget().IsVisible());
    text += "\nbutton size: " + ToString(button.GetRootWidget().GetSize());
  }
  file = storage.GetFile("SkinChangerPlus.button.txt");
  if IsDefined(file) {
    file.WriteText(text, SCPStorageWriteMode.Truncate);
  }
}

@addMethod(gameuiInventoryGameController)
public final func SCPRefreshSkinButtonState() -> Void {
  let service = SCPSelectionService.Get();

  if !IsDefined(this.scpSkinButton) {
    return;
  }

  this.scpSkinButton.SetText(SCPLocalization.Text("button.weapon_skin"));
  SCPLocalization.FitButton(this.scpSkinButton, "button.weapon_skin", 50);
  this.SCPSetButtonNote("");
  this.SCPRefreshScopeButtonState();

  // 1.7.5-test3 (TonitruiPerkon, 4 Nov: greyed on every gun, nothing underneath): this used to be one silent branch.
  // A = no gun captured; B = a gun, but not one of our look records exists at all (TweakXL did not load our yaml).
  // A gun that simply has no looks while the records ARE loaded (another mod's gun...) stays silent, as before.
  // 1.7.5-test4: our CET (Lua) half never checked in - nothing on this screen can work without it (swaps, upgrades,
  // translations), and two players' greyed buttons were fixed by reinstalling CET. Said first, whatever else applies;
  // a gun with looks keeps a clickable button (the picker still opens; its upgrade / look buttons need CET).
  let cetRunning: Bool = SCPBridgeStateService.CetRunning();
  if !IsDefined(service) || !service.HasSelection() {
    this.scpSkinButton.SetDisabled(true);
    this.SCPSetButtonNote(SCPLocalization.Text(cetRunning ? "button.note_no_weapon" : "button.note_cet_missing"));
    return;
  }
  if !service.IsSupported() {
    this.scpSkinButton.SetDisabled(true);
    if !cetRunning {
      this.SCPSetButtonNote(SCPLocalization.Text("button.note_cet_missing"));
    }
    if !SCPVariantCache.RecordsLoaded() && cetRunning {
      this.SCPSetButtonNote(SCPLocalization.Text("button.note_records_missing"));
    }
    return;
  }
  if !cetRunning {
    this.scpSkinButton.SetDisabled(false);
    this.SCPSetButtonNote(SCPLocalization.Text("button.note_cet_missing"));
    return;
  }

  // 7 Oct 2026: a quest gun that keeps its look, or a gun with no other look (Johnny's Malorian, Jackie's Nue...),
  // opens the picker for its GUN UPGRADES and ATTACHMENTS rows only - before, the button stayed dimmed and the
  // rows were out of reach (whiteremorse88). SCPExtras.UpgradesOnlyPicker.
  if SCPExtras.UpgradesOnlyPicker(service.GetItemId(), service.HasVariantOptions()) {
    this.scpSkinButton.SetDisabled(false);
    this.SCPSetButtonNote(SCPLocalization.Text("button.note_upgrades_only"));
    return;
  }

  // Iconics with nothing to wear stay dimmed (Jackie's Nue, Johnny's Malorian...: their .app has one look).
  // The rest have Items.SCPI_ looks since 1 Oct 2026 - the same iconic record in another look, so its
  // stats and ability stay; swapping to a DIFFERENT iconic record is still never offered.
  if !service.HasVariantOptions() && SCPExtras.IsQuestWeapon(service.GetItemId()) {
    this.scpSkinButton.SetDisabled(true);
    this.SCPSetButtonNote(SCPLocalization.Text("button.note_quest"));
    return;
  }
  if service.IsIconic() && !service.HasVariantOptions() {
    this.scpSkinButton.SetDisabled(true);
    this.SCPSetButtonNote(SCPLocalization.Text("button.note_iconic"));
    return;
  }

  // Nothing to choose between: dim the button and say why beside it, rather than letting the player
  // click into a picker with one dead cell.
  if !service.HasVariantOptions() {
    this.scpSkinButton.SetDisabled(true);
    this.SCPSetButtonNote(SCPLocalization.Text("button.note_no_variants"));
    return;
  }

  this.scpSkinButton.SetDisabled(false);
}

// Shown or hidden outright rather than dimmed. A dimmed "Scope Skin" on every gun without a scope
// would be a permanent dead button on the screen, and on melee weapons - which can never have one -
// it would just be wrong. Hidden costs the row nothing because the widget does not affect layout
// while it is invisible.
@addMethod(gameuiInventoryGameController)
private final func SCPRefreshScopeButtonState() -> Void {
  let service = SCPSelectionService.Get();
  let show: Bool = false;

  if !IsDefined(this.scpScopeButton) || !IsDefined(this.scpScopeButton.GetRootWidget()) {
    return;
  }
  // Again on every refresh, like the skin button: the language file may have arrived after the button was made.
  this.scpScopeButton.SetText(SCPLocalization.Text("button.scope_skin"));
  SCPLocalization.FitButton(this.scpScopeButton, "button.scope_skin", 50);

  if IsDefined(service) && service.HasSelection() {
    show = service.HasScopeOptions();
    this.SCPLogScopeOnce(service, show);
  }

  this.scpScopeButton.GetRootWidget().SetVisible(show);
  if show {
    this.scpScopeButton.SetDisabled(false);
  }
}

// Writes r6\storages\shared\SkinChangerPlus.scope.txt the first time a weapon with something in
// its scope slot is looked at. Added 23 Sep after the first scope build did nothing on Gary's game
// and the CET log had no scope command in it at all - which cannot tell "no button appeared" apart
// from "no scope fitted". The raw record is the useful line: it is what says whose scope it is.
@addMethod(gameuiInventoryGameController)
private final func SCPLogScopeOnce(service: ref<SCPSelectionService>, show: Bool) -> Void {
  let cache = SCPVariantCache.Get();
  let fileService = SCPStorageService.Get();
  let storage: ref<SCPStorage>;
  let file: ref<SCPStorageFile>;
  let raw: String = service.GetRawScopeRecordId();
  let mapped: String = service.GetScopeRecordId();
  let text: String;

  // Rewritten 23 Sep to log on EVERY refresh, not once per session. Once-per-session caught the
  // first weapon with a scope that the game happened to show, which is not necessarily the one
  // Gary was looking at when he said it did not work - and it cannot be re-triggered without
  // restarting the game. Writing every time means the file always describes the gun on screen.
  // An EMPTY raw scope is written too since build 14: the button-vanishes bug was exactly a moment
  // when the scope read as empty, and skipping those left no trace of it in this file.
  if !IsDefined(cache) || !IsDefined(fileService) {
    return;
  }

  storage = fileService.GetStorage();
  if !IsDefined(storage) {
    return;
  }

  text = "weapon: " + service.GetBaseId();
  text += "\nscope record as fitted: " + raw;
  text += "\nmapped to model: " + mapped;
  text += "\nmapped length: " + ToString(StrLen(mapped));
  text += "\nfrom another mod: " + ToString(service.IsScopeForeign());
  text += "\nlooks we can offer: " + ToString(SCPScopeCatalogue.LookCountFor(mapped));
  text += "\nfirst look: " + SCPScopeCatalogue.LookAt(mapped, 0);
  text += "\nsecond opinion (IsScopeRecord): " + ToString(SCPScopeCatalogue.IsScopeRecord(mapped));
  text += "\nHasScopeOptions says: " + ToString(service.HasScopeOptions());
  text += "\ncurrent look: " + service.GetScopeLook();
  text += "\nscope button shown: " + ToString(show);
  text += "\nselection came from: " + service.GetSelectionSource();
  text += "\nbutton widget exists: " + ToString(IsDefined(this.scpScopeButton));
  if IsDefined(this.scpScopeButton) && IsDefined(this.scpScopeButton.GetRootWidget()) {
    text += "\nbutton widget visible: " + ToString(this.scpScopeButton.GetRootWidget().IsVisible());
  }

  file = storage.GetFile("SkinChangerPlus.scope.txt");
  if IsDefined(file) {
    file.WriteText(text, SCPStorageWriteMode.Truncate);
  }
}

@addMethod(gameuiInventoryGameController)
private final func SCPResyncFromScreen(source: String) -> Void {
  let selection = SCPSelectionService.Get();
  let itemMode: wref<InventoryItemModeLogicController>;
  if IsDefined(selection) {
    itemMode = selection.GetItemModeController();
  }
  if IsDefined(itemMode) {
    itemMode.SCPResyncSelection(source);
  }
}

@addMethod(gameuiInventoryGameController)
protected cb func OnSCPScopeButtonClick(widget: wref<inkWidget>) {
  let selection = SCPSelectionService.Get();
  let popup: ref<SCPInventoryPopup>;

  this.SCPResyncFromScreen("scope-button");

  if !IsDefined(selection) || !selection.HasScopeOptions() {
    return;
  }
  // 1.6.6-test5 (Gary 26 Oct: cursor and pad lost once while using the picker): never a second picker on top of
  // an open one - two popups fight over the input and closing one can leave the other holding it.
  if IsDefined(selection.GetOpenPicker()) {
    return;
  }

  popup = new SCPInventoryPopup();
  popup.SetScopeMode(selection.GetScopeRecordId());
  popup.Open(this);
}

@addMethod(gameuiInventoryGameController)
private final func SCPSetButtonNote(text: String) -> Void {
  if !IsDefined(this.scpSkinButtonNote) {
    return;
  }
  this.scpSkinButtonNote.SetText(text);
  this.scpSkinButtonNote.SetVisible(StrLen(text) > 0);
}

@addMethod(gameuiInventoryGameController)
protected cb func OnSCPSkinButtonClick(widget: wref<inkWidget>) {
  let selection = SCPSelectionService.Get();
  let popup: ref<SCPInventoryPopup>;
  let messagePopup: ref<SCPMessagePopup>;

  this.SCPResyncFromScreen("skin-button");

  if IsDefined(selection) && IsDefined(selection.GetOpenPicker()) {
    return;                       // a picker is already open (see OnSCPScopeButtonClick)
  }

  if IsDefined(selection) && selection.HasBlockingAttachments() {
    messagePopup = new SCPMessagePopup();
    messagePopup.SetMessage(SCPLocalization.Text("popup.message_remove_attachments"));
    messagePopup.Open(this);
    return;
  }

  // Nothing to swap to: say so in one line instead of opening a picker with a single dead cell.
  // Covers iconics and the melee weapons that only ever had one look. The button is dimmed in these
  // cases, so this only runs if a disabled button ever fires anyway.
  if IsDefined(selection) && !selection.HasVariantOptions()
      && !SCPExtras.UpgradesOnlyPicker(selection.GetItemId(), selection.HasVariantOptions()) {
    messagePopup = new SCPMessagePopup();
    messagePopup.SetMessage(SCPLocalization.Text(SCPExtras.IsQuestWeapon(selection.GetItemId())
      ? "popup.quest_weapon" : (selection.IsIconic() ? "popup.iconic_no_variants" : "popup.no_variants")));
    messagePopup.Open(this);
    return;
  }

  popup = new SCPInventoryPopup();
  popup.Open(this);
}

// Re-read the weapon on screen at the moment a button is pressed. Gary, 27 Sep: with one gun selected,
// going to another gun and pressing the skin button opened the picker on the PREVIOUS gun - moving
// between weapon slots only fires the refresh hooks, which are deliberately not allowed to change the
// selection (the 23 Sep hover bug). A button press is the one moment that must always win, and the
// capture still only accepts an EQUIPPED item, so a hovered backpack gun cannot sneak in.
@addMethod(InventoryItemModeLogicController)
public final func SCPResyncSelection(source: String) -> Void {
  this.SCPSyncCurrentSelection(source, true);
}

// Game patch 2.5 (dual wield): the weapon page can show a SECOND gun column for the left hand (m_leftItemChooser);
// m_selectedItemChooser is the one the player is working in (SelectItemChooser). Read the gun from that one, so the
// skin button and the picker act on the left-hand gun when that column is active. Falls back to the main column.
@addMethod(InventoryItemModeLogicController)
public final func SCPActiveChooser() -> wref<InventoryGenericItemChooser> {
  if IsDefined(this.m_selectedItemChooser) {
    return this.m_selectedItemChooser;
  }
  return this.itemChooser;
}

@addMethod(InventoryItemModeLogicController)
private final func SCPSyncCurrentSelection(source: String, force: Bool) -> Void {
  let service = SCPSelectionService.Get();
  let chooser: wref<InventoryGenericItemChooser> = this.SCPActiveChooser();

  if !IsDefined(service) || !IsDefined(chooser) {
    return;
  }

  service.SetItemModeController(this);

  let before: String = service.DescribeSelection();
  service.CaptureSelectionFrom(chooser.GetModifiedItemData(), source, force);

  // 1.7.8-test8: a button press writes what the screen showed and what the button will act on (selection.txt)
  if StrContains(source, "button") {
    service.LogButtonSelection(FloatToStringPrec(EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance())), 2)
      + " " + source + "\n  right column: " + this.SCPDescribeChooser(this.itemChooser)
      + "\n  left column:  " + this.SCPDescribeChooser(this.m_leftItemChooser)
      + "\n  game's selected column: " + (chooser == this.m_leftItemChooser ? "left" : (chooser == this.itemChooser ? "right" : "other"))
      + "\n  selection before: " + before
      + "\n  button acts on:   " + service.DescribeSelection());
  }
}

@addMethod(InventoryItemModeLogicController)
private final func SCPDescribeChooser(c: wref<InventoryGenericItemChooser>) -> String {
  let data: InventoryItemData;
  let id: ItemID;
  if !IsDefined(c) {
    return "none";
  }
  data = c.GetModifiedItemData();
  id = InventoryItemData.GetID(data);
  if !ItemID.IsValid(id) {
    return "empty";
  }
  return TDBID.ToStringDEBUG(ItemID.GetTDBID(id)) + " key " + ToString(ItemID.GetCombinedHash(id))
    + ", tile says equipped " + ToString(InventoryItemData.IsEquipped(data))
    + ", really equipped " + ToString(SCPSelectionService.LiveEquipped(id))
    + ", tile highlighted " + ToString(IsDefined(c.GetSelectedItem()));
}

// After a swap or an upgrade: drop BOTH gun columns' cached data (2.5: either may show the changed gun).
@addMethod(InventoryItemModeLogicController)
private final func SCPDropChooserCaches() -> Void {
  if !IsDefined(this.m_InventoryManager) {
    return;
  }
  if IsDefined(this.itemChooser) {
    this.m_InventoryManager.RemoveInventoryItemFromCache(this.itemChooser.GetModifiedItemID());
  }
  if IsDefined(this.m_leftItemChooser) {
    this.m_InventoryManager.RemoveInventoryItemFromCache(this.m_leftItemChooser.GetModifiedItemID());
  }
}

// Equipping into an EMPTY slot is asynchronous: the click, UpdateAvailableItems and friends all ran
// while the slot still read as empty, so the selection was cleared and the button stayed dead until
// something else refreshed it (Gary, 21 Sep: unequip the Saratoga, pick it again from the list, button
// does nothing - then "fixes itself" later). This event fires once the slot really holds the new item.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemChooserItemChanged(e: ref<ItemChooserItemChanged>) -> Bool {
  let result = wrappedMethod(e);

  // force = true: this is the slot really taking a new item, which SHOULD move the selection.
  this.SCPAttachSkinButton("chooser-changed", true);
  // 1.5.0 test5: which tile was picked and which view it left (Gary: the gun list vanished with 6 mod slots)
  this.SCPFilterLog("chooser changed, slot " + TDBID.ToStringDEBUG(e.slotID), false);

  return result;
}

// Build 30 (Gary, 27 Sep): with a "No variations" weapon in the slot, equipping another weapon from the
// list left the button saying "No variations" until he clicked the equipped weapon. The click is
// ignored on purpose (the weapon is not equipped yet at that moment, see CaptureSelectionFrom), and
// OnItemChooserItemChanged - which the empty-slot case relies on - does not fire when a weapon
// REPLACES another in the same slot. Vanilla's own signal for "the equip has finished" is this one: it
// refreshes the chooser, so reading the chooser straight after gives the weapon now in the slot.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnDelayedItemEquipped(evt: ref<DelayedItemEquipped>) -> Bool {
  let result = wrappedMethod(evt);

  this.SCPAttachSkinButton("item-equipped", true);

  return result;
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();

  this.SCPAttachSkinButton("initialize", true);

  return result;
}

// Build 28 (Gary, 27 Sep): applying a skin to a MELEE weapon threw the list back to the ranged tab.
// Vanilla: whenever the equipped item changes (OnDelayedItemEquipped...) or the item-mod signal fires
// (OnItemModUpdatedEquiped - which our own SCPAfterSwap sends), m_currentFilter is set to Invalid, and
// UpdateAvailableItems then selects filter 0 = ranged. So APPLY remembers the tab that was open, and
// the next few rebuilds put it back instead of falling to filter 0. Only acts when the game has
// already dropped the filter, so clicking a tab yourself always wins.
@addField(InventoryItemModeLogicController)
private let scpKeepFilter: ItemFilterCategory;

@addField(InventoryItemModeLogicController)
private let scpKeepFilterUses: Int32;

// 1.6.6-test5 (Gary, 26 Oct: picking a MELEE weapon threw the list back to the guns tab): the hold could outlive
// its swap - a left-over use was spent on a later, unrelated rebuild and put back the tab of an older APPLY.
// It now lasts a few seconds after APPLY only (the swap's rebuilds come within ~1 s).
@addField(InventoryItemModeLogicController)
private let scpKeepFilterSince: Float;

// Build 31 (rc1, Gary): after a GUN or MELEE skin change the list jumped to the scope (Attachments) tab;
// a scope skin change stayed put. The list only goes to Attachments when m_viewMode is Mod, and
// OnItemModUpdatedEquiped - run by the signal SCPAfterSwap sends - sets Mod whenever the chooser's
// selected tile is not the weapon itself. NOT PROVEN that this is the path, so every step is written
// to r6\storages\shared\SkinChangerPlus.filter.txt. For a gun swap the weapon tile is re-selected
// before the signal goes out and the view is held on Item.
@addField(InventoryItemModeLogicController)
private let scpKeepItemView: Bool;

@addField(InventoryItemModeLogicController)
private let scpSwapSignalsLeft: Int32;

@addMethod(InventoryItemModeLogicController)
private final func SCPFilterLog(step: String, truncate: Bool) -> Void {
  let service = SCPStorageService.Get();
  let storage: ref<SCPStorage>;
  let file: ref<SCPStorageFile>;
  let text: String;
  // test20: off. It wrote a file line on every click in the inventory (filter.txt was for the vanishing-gun hunt,
  // solved in test8) - file writes during clicks are a suspect for the slow-equip pause.
  if true {
    return;
  }
  if !IsDefined(service) {
    return;
  }
  storage = service.GetStorage();
  if !IsDefined(storage) {
    return;
  }
  file = storage.GetFile("SkinChangerPlus.filter.txt");
  if !IsDefined(file) {
    return;
  }
  text = step + ": view " + ToString(this.m_viewMode)
    + ", current " + ToString(EnumInt(this.m_currentFilter))
    + ", saved " + ToString(EnumInt(this.m_savedFilter))
    + ", keep " + ToString(EnumInt(this.scpKeepFilter))
    + ", keepItemView " + ToString(this.scpKeepItemView)
    + ", uses " + ToString(this.scpKeepFilterUses);
  if IsDefined(this.itemChooser) {
    text += ", main tile selected " + ToString(this.itemChooser.GetSelectedItem() == this.itemChooser.GetModifiedItem());
  }
  file.WriteText(text + "\n", truncate ? SCPStorageWriteMode.Truncate : SCPStorageWriteMode.Append);
}

@addMethod(InventoryItemModeLogicController)
public final func SCPRememberFilter(gunSwap: Bool) -> Void {
  this.scpKeepFilter = this.m_savedFilter;
  this.scpKeepFilterSince = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
  this.scpKeepItemView = gunSwap;
  // a swap causes several rebuilds: the unequip, the equip, and our swap-finished signals at 0.3 s and 1 s
  this.scpKeepFilterUses = 6;
  // rc2 (filter.txt, 27 Sep): a gun swap used only 3 of the 6, so the next three rebuilds - Gary
  // clicking the scope tile - were still forced back to the weapon list. Lua sends swap-finished twice
  // after a gun swap (0.3 s and 1 s) and once after a scope swap; the hold ends with the last one.
  this.scpSwapSignalsLeft = gunSwap ? 2 : 1;
  this.SCPFilterLog(gunSwap ? "APPLY gun skin" : "APPLY scope skin", true);
}

// Build 29: build 28's version did nothing on Gary's game. He runs the More Weapon Filters mod, which
// (a) adds its own tabs - Blade = 26, Blunt = 27, Thrown = 25... as extra ItemFilterCategory values - and
// build 28 only restored the game's own Melee/Ranged; (b) wraps UpdateAvailableItems WITHOUT calling the
// wrapped method, so depending on wrap order ours may never run. Its copy still picks the tab from
// m_currentFilter, as vanilla does. So: restore ANY remembered tab, and do it in OnDelayedRefreshItems
// (the callback that calls UpdateAvailableItems), which that mod does not touch.
@addMethod(InventoryItemModeLogicController)
private final func SCPRestoreFilter() -> Void {
  if this.scpKeepFilterUses > 0
      && EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance())) - this.scpKeepFilterSince > 4.0 {
    this.scpKeepFilterUses = 0;
  }
  if this.scpKeepFilterUses > 0 && this.scpKeepItemView && Equals(this.m_viewMode, ItemViewModes.Mod) {
    this.m_viewMode = ItemViewModes.Item;
  }
  if this.scpKeepFilterUses > 0 && Equals(this.m_currentFilter, ItemFilterCategory.Invalid)
      && Equals(this.m_viewMode, ItemViewModes.Item) && NotEquals(this.scpKeepFilter, ItemFilterCategory.Invalid) {
    this.m_currentFilter = this.scpKeepFilter;
  }
  // 1.6.6-test8 (Gary: equipping a MELEE weapon throws the list back to the guns tab). Vanilla 2.5 does this itself:
  // EquipItem / OnDelayedItemEquipped set m_currentFilter = Invalid and RefreshAvailableItems(false), and
  // UpdateAvailableItems then falls to the first tab, Ranged (read from the 2.5 final.redscripts). Keep the melee tab
  // the player was on (m_savedFilter) when this screen has one. Ranged needs nothing: it is the fallback anyway.
  if Equals(this.m_currentFilter, ItemFilterCategory.Invalid) && Equals(this.m_viewMode, ItemViewModes.Item)
      && Equals(this.m_savedFilter, ItemFilterCategory.MeleeWeapons)
      && this.GetFilterButtonIndex(ItemFilterCategory.MeleeWeapons) >= 0 {
    this.m_currentFilter = ItemFilterCategory.MeleeWeapons;
  }
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnDelayedRefreshItems(evt: ref<DelayedRefreshItems>) -> Bool {
  let result: Bool;
  let logging: Bool = this.scpKeepFilterUses > 0;
  if logging {
    this.SCPFilterLog("refresh, as the game left it", false);
  }
  this.SCPRestoreFilter();
  if this.scpKeepFilterUses > 0 {
    this.scpKeepFilterUses -= 1;
  }
  result = wrappedMethod(evt);
  if logging {
    this.SCPFilterLog("refresh, done", false);
  }
  this.SCPTierLog("list rebuilt (DelayedRefreshItems)", false);
  return result;
}

// Patch 2.5: UpdateAvailableItems / RefreshAvailableItems gained "opt keepCurrentFilter: Bool" (the game's own
// way to keep the open tab through a rebuild; measured from the 2.5 final.redscripts, 22 Oct). Passed through.
@wrapMethod(InventoryItemModeLogicController)
private final func UpdateAvailableItems(opt keepCurrentFilter: Bool) -> Void {
  this.SCPRestoreFilter();
  wrappedMethod(keepCurrentFilter);

  this.SCPAttachSkinButton("UpdateAvailableItems", false);
}

// The button used to be created only from OnInitialize and UpdateAvailableItems. More Weapon Filters
// wraps UpdateAvailableItems and never calls wrappedMethod() - it reimplements the whole body - so when
// that mod loads after ours, our copy of the method is simply never reached and no button appears
// (17 Sep: this is the "button disappears with More Weapon Filters" bug). SetEquipmentArea and
// RefreshAvailableItems are two more points on the same screen: that mod wraps SetEquipmentArea but
// does call through, and leaves RefreshAvailableItems alone, so at least one of these always fires.
// SCPEnsureSkinButton returns immediately once the button exists, so the extra calls cost nothing.
// See SCPBridgeStateService.NotifySwapFinished.
//
// The attachment tile: this screen redraws its weapon's slots only when UI_ItemModSystem.
// ItemModSystemUpdated fires (-> OnItemModUpdatedEquiped -> itemChooser.RefreshItems), and only
// ItemModificationSystem's QUEUED install/remove requests fire it. Our swap changes the parts directly,
// so the tile kept the old scope (build 12). Firing the same signal runs the same vanilla refresh -
// read from the game's decompiled scripts (inventoryItemMode.swift, itemModificationSystem.swift,
// 2.31). The weapon's entry is also dropped from the data manager's cache, as vanilla does in
// OnDelayedItemEquipped, or its cached attachments stay old.
//
// The button: the capture reads the fitted scope from the live weapon (TransactionSystem), so running
// it again now that the new scope is on brings the Scope Skin button back.
@addMethod(InventoryItemModeLogicController)
public final func SCPAfterSwap() -> Void {
  let defs = GetAllBlackboardDefs();
  let bb: ref<IBlackboard>;

  this.SCPFilterLog("swap finished (before our signal)", false);
  this.SCPTierLog("swap finished - before", false);
  // a gun swap: put the selection back on the weapon tile, or the signal below switches the list to
  // the attachments (OnItemModUpdatedEquiped: view = Mod unless the weapon tile is the selected one)
  let active: wref<InventoryGenericItemChooser> = this.SCPActiveChooser();
  if this.scpKeepFilterUses > 0 && this.scpKeepItemView && IsDefined(active)
      && !(active.GetSelectedItem() == active.GetModifiedItem()) {
    active.SelectMainItem();
    this.SCPFilterLog("re-selected the weapon tile", false);
  }
  // the last swap-finished signal: hold for the one rebuild it causes, then let go
  if this.scpSwapSignalsLeft > 0 {
    this.scpSwapSignalsLeft -= 1;
    if this.scpSwapSignalsLeft == 0 && this.scpKeepFilterUses > 1 {
      this.scpKeepFilterUses = 1;
    }
  }

  if IsDefined(this.m_InventoryManager) && IsDefined(this.itemChooser) {
    this.SCPDropChooserCaches();
    this.m_InventoryManager.MarkToRebuild();
  }
  // 1.7.3 (DuxBarbarorum: mod slots gone after a skin change): the UI system's copy of the gun (tier + mod slots, made
  // once) is remade for the gun(s) in the columns, as SCPAfterExtras does - swap_engine.lua already remade the new
  // gun's copy (SCPExtrasSystem.AfterSkinChange); this catches a copy the game made again after that.
  let ui: ref<UIInventoryScriptableSystem> = UIInventoryScriptableSystem.GetInstance(GetGameInstance());
  if IsDefined(ui) {
    if IsDefined(this.itemChooser) {
      ui.SCPRefreshItem(this.itemChooser.GetModifiedItemID());
    }
    if IsDefined(this.m_leftItemChooser) {
      ui.SCPRefreshItem(this.m_leftItemChooser.GetModifiedItemID());
    }
  }
  // the main page's weapon tiles (tier colour, slot dots) redraw when we go back to it, as after a gun upgrade
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.scpRedrawOnBack = true;
  }
  bb = GameInstance.GetBlackboardSystem(GetGameInstance()).Get(defs.UI_ItemModSystem);
  if IsDefined(bb) {
    bb.SetVariant(defs.UI_ItemModSystem.ItemModSystemUpdated, ToVariant(true), true);
  }
  this.SCPAttachSkinButton("swap-finished", true);
  this.SCPTierLog("swap finished - after signal", false);
  // the selection is on the new gun now: file Lua's UNDO SKIN / REDO SKIN counts under it
  let bridgeState = SCPBridgeStateService.Get();
  if IsDefined(bridgeState) {
    bridgeState.CommitSkinHistory();
  }
  // Krausser bonus / UNDO SKIN / REDO SKIN: back into the picker on the new gun once the LAST swap-finished
  // signal is in
  let reopen = SCPSelectionService.Get();
  if this.scpSwapSignalsLeft == 0 && IsDefined(reopen) && reopen.WantsReopenAfterSwap() {
    let open: wref<SCPInventoryPopup> = reopen.GetOpenPicker();
    if IsDefined(open) {
      open.SCPBonusSwapDone(reopen.TakeReopenStatus());      // picker still open: update it in place
    } else {
      if IsDefined(this.m_inventoryController) {
        this.m_inventoryController.SCPOpenPicker();          // it was closed meanwhile: reopen it
      }
    }
  }
}

// After a gameplay-extras button (tier / slots changed on the SAME item): redraw the weapon's tile, card and mod
// slots the way SCPAfterSwap does, without its swap bookkeeping.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemModUpdatedEquiped(value: Variant) -> Bool {
  let result: Bool = wrappedMethod(value);
  this.SCPFilterLog("item-mod signal (game)", false);
  return result;
}

// BUG A (test6, Gary 4 Oct): after MAXIMIZE ALL / RESTORE ALL the gun's tier icon kept the old tier until the page
// was left; each button alone redraws fine. The screen holds an item's data in three places: the live stats (the left
// column's tile reads them through GetItemDataFromIDInLoadout), the data manager's cache (m_HashMapCache - the list
// on the right is built from it), and the UI inventory system's UIInventoryItem, whose tier is read ONCE when it is
// made and remade by the game only after a workbench upgrade (uiInventoryScriptableSystem.swift RefreshItem; part
// installs only mark its stats/mods dirty, never the tier). Which one the stale icon came from is not known yet, so
// from a MAXIMIZE ALL / RESTORE ALL press on, the next redraw steps write all of them to
// r6\storages\shared\SkinChangerPlus.tier.txt. The UI system's copy is also remade after every gun-upgrade change now,
// as the workbench does.
@addMethod(InventoryDataManagerV2)
public final func SCPPeekCachedQuality(id: ItemID) -> String {
  let key: Uint64 = ItemID.GetCombinedHash(id);
  let wrapper: ref<InventoryItemDataWrapper>;
  if !this.m_HashMapCache.KeyExist(key) {
    return "not cached";
  }
  wrapper = this.m_HashMapCache.Get(key) as InventoryItemDataWrapper;
  return IsDefined(wrapper) ? NameToString(InventoryItemData.GetQuality(wrapper.ItemData)) : "gone";
}

@addMethod(UIInventoryScriptableSystem)
public final func SCPPeekQuality(id: ItemID) -> String {
  let item: wref<UIInventoryItem> = this.m_playerItems.Get(ItemID.GetCombinedHash(id)) as UIInventoryItem;
  return IsDefined(item) ? ToString(item.GetQuality()) : "none";
}

@addMethod(UIInventoryScriptableSystem)
public final func SCPRefreshItem(id: ItemID) -> Void {
  if ItemID.IsValid(id) && this.m_playerItems.KeyExist(ItemID.GetCombinedHash(id)) {
    this.RefreshItem(id);
  }
}

@addField(InventoryItemModeLogicController)
private let scpTierLogLeft: Int32;

@addMethod(InventoryItemModeLogicController)
public final func SCPTierLogStart(button: String, fresh: Bool) -> Void {
  this.scpTierLogLeft = 40;
  this.SCPTierLog("---- " + button + " pressed", fresh);
}

@addMethod(InventoryItemModeLogicController)
public final func SCPTierLog(step: String, truncate: Bool) -> Void {
  let service = SCPStorageService.Get();
  let selection = SCPSelectionService.Get();
  let storage: ref<SCPStorage>;
  let file: ref<SCPStorageFile>;
  let id: ItemID;
  let data: wref<gameItemData>;
  let tile: InventoryItemData;
  let ui: ref<UIInventoryScriptableSystem>;
  let text: String;
  // 1.6.0 release: off - bug A was found with it (the Lua crash, not a stale cache); no file writes on clicks.
  if true {
    return;
  }
  if this.scpTierLogLeft <= 0 || !IsDefined(service) || !IsDefined(this.itemChooser) {
    return;
  }
  this.scpTierLogLeft -= 1;
  storage = service.GetStorage();
  if !IsDefined(storage) {
    return;
  }
  file = storage.GetFile("SkinChangerPlus.tier.txt");
  if !IsDefined(file) {
    return;
  }
  id = this.itemChooser.GetModifiedItemID();
  if IsDefined(selection) && selection.HasSelection() {
    id = selection.GetItemId();
  }
  data = GameInstance.GetTransactionSystem(this.m_player.GetGame()).GetItemData(this.m_player, id);
  tile = this.itemChooser.GetModifiedItemData();
  ui = UIInventoryScriptableSystem.GetInstance(this.m_player.GetGame());
  text = FloatToStringPrec(EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_player.GetGame())), 2) + " " + step
    + " | stats: Quality " + (IsDefined(data) ? FloatToString(data.GetStatValueByType(gamedataStatType.Quality)) : "?")
    + " plus " + (IsDefined(data) ? FloatToString(data.GetStatValueByType(gamedataStatType.IsItemPlus)) : "?")
    + " | left tile is this gun " + ToString(InventoryItemData.GetID(tile) == id)
    + ", its data " + NameToString(InventoryItemData.GetQuality(tile))
    + " | list cache " + (IsDefined(this.m_InventoryManager) ? this.m_InventoryManager.SCPPeekCachedQuality(id) : "?")
    + " | UI item " + (IsDefined(ui) ? ui.SCPPeekQuality(id) : "?");
  file.WriteText(text + "\n", truncate ? SCPStorageWriteMode.Truncate : SCPStorageWriteMode.Append);
}

@addMethod(InventoryItemModeLogicController)
public final func SCPAfterExtras() -> Void {
  let selection = SCPSelectionService.Get();
  let ui: ref<UIInventoryScriptableSystem> = UIInventoryScriptableSystem.GetInstance(this.m_player.GetGame());
  this.SCPTierLog("redraw (gun upgrades) - before", false);
  if IsDefined(ui) {
    if IsDefined(selection) && selection.HasSelection() {
      ui.SCPRefreshItem(selection.GetItemId());
    }
    if IsDefined(this.itemChooser) {
      ui.SCPRefreshItem(this.itemChooser.GetModifiedItemID());
    }
    if IsDefined(this.m_leftItemChooser) {
      ui.SCPRefreshItem(this.m_leftItemChooser.GetModifiedItemID());
    }
  }
  // Redraw only the gun's own column (tile, mod slots) and drop its cached data. NO ItemModSystemUpdated signal
  // and NO tab hold any more:
  //  - test4 sent the signal; the game's handler resets the tab (-1) and picks Item/Mod view from the selection.
  //  - test5 added a tab hold like the skin swap's; it grabbed the Attachments tab (6) and SCPRestoreFilter then
  //    forced Item view + that tab while Gary clicked through mod slots - clicking the gun showed an attachments
  //    list and "all the guns disappeared" (filter.txt, 2 Oct). Mods the buttons send to the backpack still go
  //    through the game's own RemoveItemPart request, which refreshes the screen the vanilla way.
  this.SCPFilterLog("gun upgrades button (redraw only)", false);
  if IsDefined(this.m_InventoryManager) && IsDefined(this.itemChooser) {
    this.SCPDropChooserCaches();
    // the gun the picker works on may be one in the list, not the one in the left column
    if IsDefined(selection) && selection.HasSelection() {
      this.m_InventoryManager.RemoveInventoryItemFromCache(selection.GetItemId());
    }
    this.m_InventoryManager.MarkToRebuild();
    this.itemChooser.RefreshItems();
    if IsDefined(this.m_leftItemChooser) {
      this.m_leftItemChooser.RefreshItems();       // 2.5: the left-hand gun's column
    }
  }
  this.SCPTierLog("redraw (gun upgrades) - after", false);
  // The main inventory page (paper doll + 3 weapon slots) redraws its tiles only on the "item equipped" /
  // "item mod changed" signals (inventoryGameController.swift RegisterToBB -> OnRefreshUI), and we no longer
  // send the second one (see above). So its weapon tile kept the old tier colour until the inventory was
  // reopened (Gary, 3 Oct: Nekomata grey after TIER 5++). Ask it to redraw when we go back to it instead.
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.scpRedrawOnBack = true;
  }
}

@addField(gameuiInventoryGameController)
public let scpRedrawOnBack: Bool;

// Back from the weapon list to the main page: if a GUN UPGRADES button changed a weapon meanwhile, do what the
// game's own delayed refresh does (OnDelayedRefreshUI: MarkToRebuild + RefreshUI), once.
@wrapMethod(gameuiInventoryGameController)
private final func OpenDefaultMode(opt openingMenu: Bool) -> Void {
  wrappedMethod(openingMenu);
  if this.scpRedrawOnBack {
    this.scpRedrawOnBack = false;
    if IsDefined(this.m_InventoryManager) {
      this.m_InventoryManager.MarkToRebuild();
    }
    this.RefreshUI();
  }
}

@addMethod(InventoryItemModeLogicController)
private final func SCPAttachSkinButton(source: String, force: Bool) -> Void {
  this.SCPSyncCurrentSelection(source, force);
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.SCPEnsureSkinButton();
    this.m_inventoryController.SCPRefreshSkinButtonState();
  }
}

@wrapMethod(InventoryItemModeLogicController)
private final func SetEquipmentArea(equipmentArea: gamedataEquipmentArea) -> Void {
  wrappedMethod(equipmentArea);

  // 1.7.3: the button only on the weapon screen (not clothes / wardrobe outfits / cyberware) - see SCPSetWeaponArea
  if IsDefined(this.m_inventoryController) {
    let areas: array<gamedataEquipmentArea> = this.GetEquipmentAreas();
    this.m_inventoryController.SCPSetWeaponArea(Equals(equipmentArea, gamedataEquipmentArea.Weapon)
      || ArrayContains(areas, gamedataEquipmentArea.Weapon));
  }
  this.SCPAttachSkinButton("equipment-area", false);
  this.SCPTierLog("weapon page opened", false);
}

@wrapMethod(InventoryItemModeLogicController)
private final func RefreshAvailableItems(opt keepCurrentFilter: Bool) -> Void {
  wrappedMethod(keepCurrentFilter);

  this.SCPAttachSkinButton("RefreshAvailableItems", false);
}

@wrapMethod(InventoryItemModeLogicController)
private final func HandleItemClick(const itemData: script_ref<InventoryItemData>, actionName: ref<inkActionName>, opt displayContext: ItemDisplayContext, opt isPlayerLocked: Bool) -> Void {
  let service = SCPSelectionService.Get();

  wrappedMethod(itemData, actionName, displayContext, isPlayerLocked);

  if IsDefined(service) {
    service.CaptureSelection(Deref(itemData));
  }

  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.SCPRefreshSkinButtonState();
  }
}

// ---- Preview, shown by the inventory screen itself ---------------------------------
// This is the same call the vanilla inventory makes when you preview a gun. The item
// id is built from the chosen record; for our pinned records the look is fixed by the
// record, so the preview shows exactly what APPLY will give. Nothing is created.

@addField(InventoryItemModeLogicController)
private let scpPreviewToken: ref<inkGameNotificationToken>;

@addMethod(InventoryItemModeLogicController)
public final func SCPShowPreview(recordId: String, label: String) -> Bool {
  let tdbid: TweakDBID = TDBID.Create(recordId);
  let itemID: ItemID;

  // Guard added 23 Sep after a report that PREVIEW crashes the game (Nexus comments). We hand the
  // vanilla preview an ItemID built from a record id; if that record is not in TweakDB - our tweak
  // file failed to load, another mod removed the record, a save refers to something no longer
  // there - the preview is being asked to build an item from nothing. Refusing here turns a
  // possible hard crash into a status line. This is NOT a confirmed diagnosis of that report, just
  // the one unchecked assumption in this path.
  if !TDBID.IsValid(tdbid) || !IsDefined(TweakDBInterface.GetItemRecord(tdbid)) {
    return false;
  }

  itemID = ItemID.FromTDBID(tdbid);
  return this.SCPShowPreviewItem(itemID, label);
}

// The scope picker's preview (build 23). How it works, and why, from Gary's tests:
//   - the item previewer (item_preview.inkwidget) never draws attachments: a loose scope shows
//     nothing (build 13), a gun shows bare whether the scope is fitted (14) or in its record (15);
//   - the wardrobe previewer (garment_item_preview.inkwidget, WardrobeSetPreviewGameController)
//     DOES draw a real item's fitted scope (build 21), but giving items to its puppet CRASHED the
//     game (20), and showing the equipped gun was janky while a scope swap was half done (21).
// So Lua makes a temporary gun wearing the chosen scope look in the PLAYER's inventory
// (swap_engine.make_preview_items), this shows that item in the wardrobe previewer, and Lua deletes
// it once IsScopePreviewOpen() goes false (inventory_ui.tick). The real gun is never touched.
@addMethod(InventoryItemModeLogicController)
public final func SCPShowScopePreviewItem(gun: ItemID, label: String) -> Bool {
  let bridge = SCPBridgeStateService.Get();
  let selection = SCPSelectionService.Get();
  if !ItemID.IsValid(gun) {
    return false;
  }
  if IsDefined(selection) {
    selection.SetPreviewScopePart(label);         // only read by the wardrobe wrap, for its log
  }
  let data = new InventoryItemPreviewData();
  data.itemID = gun;
  data.itemName = label;
  data.itemDescription = "";
  data.requiredLevel = 0;
  data.queueName = n"modal_popup_fullscreen";
  // Build 25: our own copy of garment_item_preview.inkwidget (SkinChangerPlus_Preview.archive, made by
  // tools/make-preview-widget.py). Identical except its one camera setup is closer: slot UI_Preview
  // (hip height, 0.925 m) at zoom 2 = about 1 m of picture. Build 25 used UISlotPreview_Weapon and the
  // camera sat on the floor (that slot is bound to a bone this preview does not resolve).
  // Build 27 (Gary's build 26 screenshots): rifles and SMGs sit well in that picture, but V holds a
  // handgun up beside the head, above its top edge. Handguns and revolvers use a second copy whose
  // camera is the 1.43 m point (UISlotPreview_UpperBody) at zoom 1.8.
  data.notificationName = n"skinchangerplus\\ui\\scope_preview.inkwidget";
  // Build 28 (build 27 screenshots): the Nue is right in the high one; the Crusher is held up like a
  // handgun and the Tactician across the upper chest, both cut off in the low one -> shotguns go high.
  let gunType: gamedataItemType = RPGManager.GetItemType(gun);
  if IsDefined(selection) {
    selection.SetPreviewScopePart(label + " | gun type " + ToString(gunType));   // into preview.txt
  }
  if Equals(gunType, gamedataItemType.Wea_Handgun) || Equals(gunType, gamedataItemType.Wea_Revolver)
      || Equals(gunType, gamedataItemType.Wea_Shotgun) {
    data.notificationName = n"skinchangerplus\\ui\\scope_preview_high.inkwidget";
  }
  // Build 29: the Crusher is held muzzle-up beside the head, so most of it was above the high camera's
  // top edge (build 28 screenshot). It gets the same point from further back. Its record carries the
  // tag "Crusher" (base_crusher.tweak).
  let gunRecord: ref<Item_Record> = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(gun));
  if IsDefined(gunRecord) && gunRecord.TagsContains(n"Crusher") {
    data.notificationName = n"skinchangerplus\\ui\\scope_preview_tall.inkwidget";
  }
  data.isBlocking = true;
  data.useCursor = true;
  this.scpPreviewToken = this.ShowGameNotification(data);
  if !IsDefined(this.scpPreviewToken) {
    return false;
  }
  if IsDefined(bridge) {
    bridge.SetScopePreviewOpen(true);
  }
  this.scpPreviewToken.RegisterListener(this, n"OnSCPPreviewClosed");
  return true;
}

// Back to the scope picker when the preview could not be shown, so the player is not stranded.
@addMethod(InventoryItemModeLogicController)
public final func SCPReopenPicker() -> Void {
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.SCPOpenPicker();
  }
}

// Builds 16 and 17 hooked GarmentItemPreviewGameController / BaseGarmentItemPreviewGameController.
// SetViewData, and neither ever ran (no log file). The widget file says why: garment_item_preview.
// inkwidget is driven by gameuiWardrobeSetPreviewGameController (WardrobeSetPreviewGameController in
// the scripts), whose OnPreviewInitialized dresses the puppet in the player's clothes, empties both
// weapon slots and then PreviewEquipAndForceShowItem(data.itemID) - so the gun Gary saw in V's hand
// WAS ours, placed by that native call. The scope is fitted to it right after.
// Each step goes to r6\storages\shared\SkinChangerPlus.preview.txt.
// Build 24. Build 23 showed the temporary gun in V's hand but BARE, although the CET log says the
// scope was fitted (InstallItemPart is synchronous - ForcePartInSlot) and build 21 showed the
// EQUIPPED gun with its scope. The game's own inventory V is dressed by copying the player's item
// data, parts included, onto the puppet: TransactionSystem.GivePreviewItemByItemData(puppet, data)
// (gameuiInGameMenuGameController.OnPuppetReady). So, BEFORE the vanilla step, this hands the puppet
// that copy of our temporary gun, and logs what the player's gun and the puppet's copy hold before
// and after. The log is written before each step, so a crash still leaves the last step on disk.
abstract class SCPPreviewProbe {
  public static func DescribeParts(data: wref<gameItemData>) -> String {
    let parts: array<InnerItemData>;
    let text: String = "";
    let i: Int32 = 0;
    if !IsDefined(data) {
      return "(no item data)";
    }
    data.GetItemParts(parts);
    text = ToString(ArraySize(parts)) + " parts";
    while i < ArraySize(parts) {
      text += "\n    " + TDBID.ToStringDEBUG(InnerItemData.GetSlotID(parts[i])) + " = "
        + TDBID.ToStringDEBUG(ItemID.GetTDBID(InnerItemData.GetItemID(parts[i])));
      i += 1;
    }
    return text;
  }
}

@wrapMethod(WardrobeSetPreviewGameController)
protected cb func OnPreviewInitialized() -> Bool {
  let result: Bool;
  let selection = SCPSelectionService.Get();
  let scope: String;
  let puppet: ref<gamePuppet>;
  let player: ref<GameObject>;
  let ts: ref<TransactionSystem>;
  let text: String;
  let gun: ItemID;
  let previewID: ItemID;
  let playerData: wref<gameItemData>;
  let slot: TweakDBID = t"AttachmentSlots.WeaponRight";

  scope = IsDefined(selection) ? selection.TakePreviewScopePart() : "";
  if StrLen(scope) == 0 || !IsDefined(this.m_data) {
    return wrappedMethod();         // an ordinary wardrobe / clothes preview: left alone
  }

  text = "build 24; scope asked for: " + scope;
  gun = this.m_data.itemID;
  text += "\ngun asked for: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun));
  puppet = this.GetGamePuppet();
  text += "\npuppet defined before the vanilla step: " + ToString(IsDefined(puppet));
  if IsDefined(puppet) {
    ts = GameInstance.GetTransactionSystem(puppet.GetGame());
    player = GetPlayer(puppet.GetGame());
    playerData = ts.GetItemData(player, gun);
    text += "\nplayer holds this exact gun: " + ToString(IsDefined(playerData));
    text += "\nplayer's gun: " + SCPPreviewProbe.DescribeParts(playerData);
    previewID = ts.CreatePreviewItemID(gun);
    text += "\npuppet already has a copy: " + ToString(ts.HasItem(puppet, previewID));
    if IsDefined(playerData) {
      SCPPreviewLog.Write(text + "\n>> about to GivePreviewItemByItemData");
      text += "\nGivePreviewItemByItemData: " + ToString(ts.GivePreviewItemByItemData(puppet, playerData));
      text += "\npuppet's copy after giving: " + SCPPreviewProbe.DescribeParts(ts.GetItemData(puppet, previewID));
    }
  }
  SCPPreviewLog.Write(text + "\n>> about to run the vanilla step");

  result = wrappedMethod();

  text += "\nvanilla step done";
  puppet = this.GetGamePuppet();
  text += "\npuppet defined: " + ToString(IsDefined(puppet));
  if IsDefined(puppet) && !IsDefined(ts) {
    ts = GameInstance.GetTransactionSystem(puppet.GetGame());
    previewID = ts.CreatePreviewItemID(gun);
  }
  if IsDefined(puppet) {
    text += "\npuppet has the copy after the vanilla step: " + ToString(ts.HasItem(puppet, previewID));
    text += "\npuppet's copy: " + SCPPreviewProbe.DescribeParts(ts.GetItemData(puppet, previewID));
    text += "\npuppet has the plain id: " + ToString(ts.HasItem(puppet, gun));
  }
  // Build 18 measured: the gun the native PreviewEquipAndForceShowItem puts in V's hand is NOT in the
  // puppet's WeaponRight slot as far as TransactionSystem can see ("gun in WeaponRight: <none>"), so
  // there was nothing to fit a scope to. Build 19 gives the puppet OUR OWN gun item through
  // TransactionSystem - exactly how the game's own BaseGarmentItemPreviewGameController.SetViewData
  // dresses this kind of puppet - fits the scope to it, then puts it in the hand slot.
  // (Build 18 also asked for camera setup 1 and the screen went BLANK: this widget has only one camera
  // setup, index 0 "UI_Preview" - read from garment_item_preview.inkwidget. No camera request now.)
  if IsDefined(puppet) {
    ts = GameInstance.GetTransactionSystem(puppet.GetGame());
    // Build 20 gave the puppet a gun and a scope here (GiveItem / AddPart / AddItemToSlot) and the game
    // CRASHED - access violation reading 0x15D, CrashReporter 27 Sep 12:41. Build 21 makes no item
    // calls on this puppet at all; the real gun went in through the viewer's own step (see
    // SCPShowScopePreview). Reading the slot was safe in build 18, so only that stays.
    text += "\ngun in WeaponRight: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(ts.GetItemInSlot(puppet, slot).GetItemID()));
  }
  SCPPreviewLog.Write(text);
  return result;
}

@addMethod(InventoryItemModeLogicController)
private final func SCPShowPreviewItem(itemID: ItemID, label: String) -> Bool {
  let data = new InventoryItemPreviewData();
  data.itemID = itemID;
  data.itemName = label;
  data.itemDescription = "";
  // 1.7.10-test10: the preview's evolution line (icon + text under the name) is drawn from itemEvolution. Left unset it
  // stays at the enum's first value, Blade, so every gun previewed from the picker said "Sharp and lethal. Be careful
  // not to cut yourself." (Gary, Pozhar, 10 Dec). The game's own inventory fills it from the item; so do we.
  data.itemEvolution = RPGManager.GetWeaponEvolution(itemID);
  data.requiredLevel = 0;
  data.queueName = n"modal_popup_fullscreen";
  data.notificationName = n"base\\gameplay\\gui\\widgets\\notifications\\item_preview.inkwidget";
  data.isBlocking = true;
  data.useCursor = true;

  this.scpPreviewToken = this.ShowGameNotification(data);
  if !IsDefined(this.scpPreviewToken) {
    return false;
  }

  this.scpPreviewToken.RegisterListener(this, n"OnSCPPreviewClosed");
  return true;
}

@addMethod(InventoryItemModeLogicController)
protected cb func OnSCPPreviewClosed(data: ref<inkGameNotificationData>) -> Bool {
  let bridge = SCPBridgeStateService.Get();
  this.scpPreviewToken = null;
  // Lua deletes the scope preview's temporary gun and scope once this goes false
  if IsDefined(bridge) {
    bridge.SetScopePreviewOpen(false);
  }

  // 1.7.10-test2: a colour probe started from the CET console (in the backpack, not from the picker) does not open
  // the picker when it closes (ColourPreview.reds SCPShowColourPreview)
  if this.SCPTakeNoReopen() {
    return true;
  }
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.SCPOpenPicker();
  }
  return true;
}

@addMethod(gameuiInventoryGameController)
public final func SCPOpenPicker() -> Void {
  let selection = SCPSelectionService.Get();
  if IsDefined(selection) && IsDefined(selection.GetOpenPicker()) {
    return;                       // already open: no second picker on top (see OnSCPScopeButtonClick)
  }
  let popup = new SCPInventoryPopup();
  // A preview started from the SCOPE picker comes back to the scope picker.
  if IsDefined(selection) {
    let scopeRecord: String = selection.TakeResumeScope();
    if StrLen(scopeRecord) > 0 {
      popup.SetScopeMode(scopeRecord);
    }
  }
  popup.Open(this);
}
