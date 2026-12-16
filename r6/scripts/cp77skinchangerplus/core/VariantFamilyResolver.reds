// * Резолвер родини скінів: п'ять фільтрів для пошуку варіантів зброї в TweakDB.

public class SCPVariantFamilyResolver extends IScriptable {

  public static func GetFamilyVariantsByTDBID(weaponTDBID: TweakDBID) -> array<TweakDBID> {
    let variants: array<TweakDBID> = [];

    let baseAppearanceRes: String = SCPVariantFamilyResolver.GetAppearanceResourceName(weaponTDBID);
    if Equals(baseAppearanceRes, "") {
      return variants;
    }

    // (family token no longer gates the match - kept only because GetVariantDisplayLabel uses it)
    let baseRarity: String = SCPVariantFamilyResolver.ExtractRarityToken(weaponTDBID);

    let allWeaponRecords = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");

    for record in allWeaponRecords {
      if IsDefined(record) {
        let recordID: TweakDBID = record.GetID();
        let candidateAppearanceRes: String = SCPVariantFamilyResolver.GetAppearanceResourceName(recordID);
        let isSelf: Bool = Equals(SCPRecordNames.Of(recordID), SCPRecordNames.Of(weaponTDBID));

        // A weapon's family is everything sharing its appearance RESOURCE - that resource is exactly
        // "the set of looks this weapon model can wear", so it is the right and only test. The name
        // token is no longer used at all:
        //   - it let whole other weapons in, because it matched anywhere in the name. The Iron Pipe
        //     offered the Tire Iron ("Iron" matched Preset_Tire_Iron_Default), the Machete offered the
        //     Borg Machete, the Knife offered Kurtz's, the Baton offered the Cattle Prod.
        //   - and it also kept the RIGHT looks out. A quest machete is Preset_Psycho_mq030, token
        //     "Psycho", so it only ever matched other Psycho records - none of which are pinned. Once
        //     0.9.5 stopped offering unpinned records, that weapon reported "No variations" despite
        //     being a plain machete with three looks sitting right there (Gary, 18 Sep).
        // Weapons that share one .app but are genuinely different, like the machete and the fanged axe,
        // still have their OWN appearance resource, so this does not merge them.
        let isMatch: Bool = !Equals(candidateAppearanceRes, "")
                            && Equals(candidateAppearanceRes, baseAppearanceRes);
        // Rarity: a plain gun is never offered a "_Legendary" record. But a "_Legendary" gun (Gary's
        // Preset_Nekomata_Pimp_Legendary, 2 Oct 2026 - a boss drop) used to be offered ONLY other
        // _Legendary records, of which there are none with looks, so its button stayed dark. It now gets
        // the plain looks of its family too; a skin change keeps its tier and stats as for any gun.
        let candidateRarity: String = SCPVariantFamilyResolver.ExtractRarityToken(recordID);
        if isMatch
           && Equals(SCPVariantFamilyResolver.StandaloneLine(recordID), SCPVariantFamilyResolver.StandaloneLine(weaponTDBID))
           && (Equals(candidateRarity, baseRarity) || (StrLen(baseRarity) > 0 && StrLen(candidateRarity) == 0))
           && (isSelf || !SCPVariantFamilyResolver.IsKnownTechnicalVariant(recordID))
           && (isSelf || !SCPVariantFamilyResolver.IsIconicVariant(recordID)) {
          ArrayPush(variants, recordID);
        }
      }
    }

    return variants;
  }

  // The Shigure, Nowaki and Tamayura are Arasaka's own guns, but the game builds them as records of the
  // Saratoga, Masamune and Nue (Preset_Saratoga_Arasaka_2077 etc.) on the same appearance resource, so
  // the resource test above made each one a "skin" of the other (Gary, 21 Sep: "the Shigure is a
  // different gun"). Each is its own line now: the base gun never offers them, and holding one offers
  // only its own looks - one each today, so the button dims with "No variations", as on melee.
  // Deliberately limited to those three; the katana's Arasaka records are unpinned and left alone.
  public static func StandaloneLine(recordID: TweakDBID) -> String {
    let name: String = StrLower(SCPRecordNames.Of(recordID));
    if StrContains(name, "preset_saratoga_arasaka_20") {
      return "shigure";
    }
    if StrContains(name, "preset_masamune_arasaka_20") {
      return "nowaki";
    }
    if StrContains(name, "preset_nue_arasaka_20") {
      return "tamayura";
    }
    // 1.7.4 (Gary, 2 Nov: a plain Knife given the Witcher look turned into "Boar Carver"). The 2.5 Boar Carver is a
    // named weapon built on the plain Knife (own name, description, thrown model "boarcarver", Witcher_Knife tag,
    // boar_carver_owned fact) - not just a look. Its own line now; plain knives get the same look on their OWN record,
    // Items.SCP_Preset_Knife_Default__tw3 (skinchangerplus.yaml), so they keep the name "Knife".
    // Also matches our old Items.SCP_Preset_Knife_Boar_Carver__tw3, which stays for saves.
    if StrContains(name, "preset_knife_boar_carver") {
      return "boarcarver";
    }
    return "";
  }

  public static func GetFamilyVariants(weaponItemID: ItemID) -> array<TweakDBID> {
    return SCPVariantFamilyResolver.GetFamilyVariantsByTDBID(ItemID.GetTDBID(weaponItemID));
  }

  // * Для Iconic зброї: шукає тільки skin-варіанти ТІЄЇ САМОЇ зброї.
  // * Items.Preset_Nue_Kongou → приймає Items.Preset_Nue_Kongou_* але НЕ Items.Preset_Nue_Seraph.
  // * Це запобігає свапу між різними NPC-зброями (різні здібності, різний тір).
  public static func GetIconicFamilyVariantsByTDBID(weaponTDBID: TweakDBID) -> array<TweakDBID> {
    let variants: array<TweakDBID> = [];

    let baseRarity: String = SCPVariantFamilyResolver.ExtractRarityToken(weaponTDBID);
    let baseIdStr: String = SCPRecordNames.Of(weaponTDBID);
    let weaponToken: String = SCPVariantFamilyResolver.ExtractWeaponToken(weaponTDBID);

    if Equals(weaponToken, "") {
      return variants;
    }

    let allWeaponRecords = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");

    for record in allWeaponRecords {
      if IsDefined(record) {
        let recordID: TweakDBID = record.GetID();
        let isSelf: Bool = Equals(SCPRecordNames.Of(recordID), baseIdStr);

        let candidateAppearanceRes: String = SCPVariantFamilyResolver.GetAppearanceResourceName(recordID);
        if !Equals(candidateAppearanceRes, "")
           && SCPVariantFamilyResolver.HasWeaponToken(recordID, weaponToken)
           && Equals(SCPVariantFamilyResolver.ExtractRarityToken(recordID), baseRarity)
           && (isSelf || !SCPVariantFamilyResolver.IsKnownTechnicalVariant(recordID))
           && SCPVariantFamilyResolver.IsIconicVariant(recordID) {
          ArrayPush(variants, recordID);
        }
      }
    }

    return variants;
  }

  // * "Items.Preset_Nue_Kongou" → "Kongou" (позиція [2] після "Preset")
  // * "Items.Preset_Nue_Kongou_MySkin" → "Kongou" (теж позиція [2])
  private static func ExtractWeaponToken(recordID: TweakDBID) -> String {
    let full: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return "";
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");

    // Формат: Preset_Family_Weapon[_Variant...]
    if ArraySize(underscoreParts) < 3 || !Equals(underscoreParts[0], "Preset") {
      return "";
    }

    return underscoreParts[2];
  }

  // * Перевіряє що кандидат має weaponToken на позиції [2]: Preset_Family_WEAPON[_...]
  private static func HasWeaponToken(recordID: TweakDBID, weaponToken: String) -> Bool {
    return Equals(SCPVariantFamilyResolver.ExtractWeaponToken(recordID), weaponToken);
  }

  public static func GetFamilyLabel(weaponTDBID: TweakDBID) -> String {
    let token: String = SCPVariantFamilyResolver.ExtractFamilyToken(weaponTDBID);
    if !Equals(token, "") {
      return token;
    }
    return SCPVariantFamilyResolver.GetVariantDisplayLabel(weaponTDBID);
  }

  // * останнє слово імені запису; "" = базовий тір (без суфікса рідкості)
  // * одиничні суфікси C/U/R/E/L - скорочення TweakDB для стандартних тірів
  public static func ExtractRarityToken(recordID: TweakDBID) -> String {
    let full: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return "";
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    if ArraySize(underscoreParts) == 0 {
      return "";
    }

    let lastWord: String = underscoreParts[ArraySize(underscoreParts) - 1];
    let knownRarities: array<String> = ["Common", "Uncommon", "Rare", "Epic", "Legendary", "C", "U", "R", "E", "L"];

    let i: Int32 = 0;
    while i < ArraySize(knownRarities) {
      if Equals(lastWord, knownRarities[i]) {
        return lastWord;
      }
      i += 1;
    }
    return "";
  }

  // * "Items.Preset_Carnage_Edgerunners" -> "Carnage"; "" якщо не Preset_X_Y
  private static func ExtractFamilyToken(recordID: TweakDBID) -> String {
    let full: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return "";
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    if ArraySize(underscoreParts) < 2 {
      return "";
    }
    if !Equals(underscoreParts[0], "Preset") {
      return "";
    }

    // * "Preset_Base_Lexington" - Base є службовим плейсхолдером, справжній токен на позиції [2]
    if Equals(underscoreParts[1], "Base") && ArraySize(underscoreParts) >= 3 {
      return underscoreParts[2];
    }

    return underscoreParts[1];
  }

  // * м'яка перевірка: familyToken може бути на будь-якій позиції (напр. Preset_V_Unity)
  private static func MatchesFamilyToken(recordID: TweakDBID, familyToken: String) -> Bool {
    if Equals(familyToken, "") {
      return true;
    }

    let candidateFull: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(candidateFull, ".");
    if ArraySize(dotParts) == 0 {
      return false;
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    if ArraySize(underscoreParts) < 2 {
      return false;
    }
    if !Equals(underscoreParts[0], "Preset") {
      return false;
    }

    let i: Int32 = 1;
    while i < ArraySize(underscoreParts) {
      if Equals(underscoreParts[i], familyToken) {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // * технічні/службові варіанти за токеном у назві (евристика, не гарантія)
  // ! "Scene" фільтрується по імені - в TweakDB немає маркуючого тегу на таких записах
  public static func IsKnownTechnicalVariant(recordID: TweakDBID) -> Bool {
    let full: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return false;
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    let knownTechnicalTokens: array<String> = ["Unbreakable", "Retrofix", "Left", "Hand", "Base", "Scene"];

    let i: Int32 = 0;
    while i < ArraySize(underscoreParts) {
      let j: Int32 = 0;
      while j < ArraySize(knownTechnicalTokens) {
        if Equals(underscoreParts[i], knownTechnicalTokens[j]) {
          return true;
        }
        j += 1;
      }
      i += 1;
    }
    return false;
  }

  // * теги читаються через GetFlat - типізовані record-методи не підтверджені в API
  private static func GetRecordTags(recordID: TweakDBID) -> array<CName> {
    let idString: String = SCPRecordNames.Of(recordID);
    let fieldTDBID: TweakDBID = TDBID.Create(idString + ".tags");
    let value = TweakDBInterface.GetFlat(fieldTDBID);
    let tags: array<CName>;

    if IsDefined(value) {
      tags = FromVariant<array<CName>>(value);
    }

    return tags;
  }

  // * квестова/NPC-зброя має тег "IconicWeapon" у TweakDB-записі
  public static func IsIconicWeapon(weaponTDBID: TweakDBID) -> Bool {
    return SCPVariantFamilyResolver.IsIconicVariant(weaponTDBID);
  }

  private static func IsIconicVariant(recordID: TweakDBID) -> Bool {
    let tags: array<CName> = SCPVariantFamilyResolver.GetRecordTags(recordID);
    return ArrayContains(tags, n"IconicWeapon");
  }

  public static func GetAppearanceResourceName(recordID: TweakDBID) -> String {
    let idString: String = SCPRecordNames.Of(recordID);
    let fieldTDBID: TweakDBID = TDBID.Create(idString + ".appearanceResourceName");
    let value = TweakDBInterface.GetFlat(fieldTDBID);

    if IsDefined(value) {
      return ToString(value);
    }
    return "";
  }

  // * повертає частину імені після токена родини: "Preset_Unity_Neon" -> "Neon"
  public static func GetVariantDisplayLabel(recordID: TweakDBID) -> String {
    let full: String = SCPRecordNames.Of(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return full;
    }
    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];

    let familyToken: String = SCPVariantFamilyResolver.ExtractFamilyToken(recordID);
    if Equals(familyToken, "") {
      return nameOnly;
    }

    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    let tailParts: array<String> = [];
    let foundFamily: Bool = false;
    let i: Int32 = 0;
    while i < ArraySize(underscoreParts) {
      if foundFamily {
        ArrayPush(tailParts, underscoreParts[i]);
      } else {
        if Equals(underscoreParts[i], familyToken) {
          foundFamily = true;
        }
      }
      i += 1;
    }

    if ArraySize(tailParts) == 0 {
      return nameOnly;
    }

    let label: String = "";
    i = 0;
    while i < ArraySize(tailParts) {
      if StrLen(label) > 0 {
        label += " ";
      }
      label += tailParts[i];
      i += 1;
    }
    return label;
  }
}
