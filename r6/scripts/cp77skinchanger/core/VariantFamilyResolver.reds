// * Резолвер родини скінів: п'ять фільтрів для пошуку варіантів зброї в TweakDB.

public class VariantFamilyResolver extends IScriptable {

  public static func GetFamilyVariantsByTDBID(weaponTDBID: TweakDBID) -> array<TweakDBID> {
    let variants: array<TweakDBID> = [];

    let baseAppearanceRes: String = VariantFamilyResolver.GetAppearanceResourceName(weaponTDBID);
    if Equals(baseAppearanceRes, "") {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] appearanceResourceName not found for " + TDBID.ToStringDEBUG(weaponTDBID));
      return variants;
    }

    let familyToken: String = VariantFamilyResolver.ExtractFamilyToken(weaponTDBID);
    let baseRarity: String = VariantFamilyResolver.ExtractRarityToken(weaponTDBID);

    let allWeaponRecords = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");

    for record in allWeaponRecords {
      if IsDefined(record) {
        let recordID: TweakDBID = record.GetID();
        let candidateAppearanceRes: String = VariantFamilyResolver.GetAppearanceResourceName(recordID);
        let isSelf: Bool = Equals(TDBID.ToStringDEBUG(recordID), TDBID.ToStringDEBUG(weaponTDBID));

        let isMatch: Bool;
        if !Equals(familyToken, "") {
          isMatch = !Equals(candidateAppearanceRes, "")
                    && VariantFamilyResolver.MatchesFamilyToken(recordID, familyToken);
        } else {
          isMatch = !Equals(candidateAppearanceRes, "")
                    && Equals(candidateAppearanceRes, baseAppearanceRes);
        }
        if isMatch
           && Equals(VariantFamilyResolver.ExtractRarityToken(recordID), baseRarity)
           && (isSelf || !VariantFamilyResolver.IsKnownTechnicalVariant(recordID))
           && (isSelf || !VariantFamilyResolver.IsIconicVariant(recordID)) {
          ArrayPush(variants, recordID);
        }
      }
    }

LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found " + ToString(ArraySize(variants)) + " variants in family \"" + baseAppearanceRes + "\"");
    return variants;
  }

  public static func GetFamilyVariants(weaponItemID: ItemID) -> array<TweakDBID> {
    return VariantFamilyResolver.GetFamilyVariantsByTDBID(ItemID.GetTDBID(weaponItemID));
  }

  public static func GetFamilyLabel(weaponTDBID: TweakDBID) -> String {
    let token: String = VariantFamilyResolver.ExtractFamilyToken(weaponTDBID);
    if !Equals(token, "") {
      return token;
    }
    return VariantFamilyResolver.GetVariantDisplayLabel(weaponTDBID);
  }

  // * останнє слово імені запису; "" = базовий тір (без суфікса рідкості)
  // * одиничні суфікси C/U/R/E/L - скорочення TweakDB для стандартних тірів
  private static func ExtractRarityToken(recordID: TweakDBID) -> String {
    let full: String = TDBID.ToStringDEBUG(recordID);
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
    let full: String = TDBID.ToStringDEBUG(recordID);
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

    let candidateFull: String = TDBID.ToStringDEBUG(recordID);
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
  private static func IsKnownTechnicalVariant(recordID: TweakDBID) -> Bool {
    let full: String = TDBID.ToStringDEBUG(recordID);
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
    let idString: String = TDBID.ToStringDEBUG(recordID);
    let fieldTDBID: TweakDBID = TDBID.Create(idString + ".tags");
    let value = TweakDBInterface.GetFlat(fieldTDBID);
    let tags: array<CName>;

    if IsDefined(value) {
      tags = FromVariant<array<CName>>(value);
    }

    return tags;
  }

  // * квестова/NPC-зброя має тег "IconicWeapon" у TweakDB-записі
  private static func IsIconicVariant(recordID: TweakDBID) -> Bool {
    let tags: array<CName> = VariantFamilyResolver.GetRecordTags(recordID);
    return ArrayContains(tags, n"IconicWeapon");
  }

  private static func GetAppearanceResourceName(recordID: TweakDBID) -> String {
    let idString: String = TDBID.ToStringDEBUG(recordID);
    let fieldTDBID: TweakDBID = TDBID.Create(idString + ".appearanceResourceName");
    let value = TweakDBInterface.GetFlat(fieldTDBID);

    if IsDefined(value) {
      return ToString(value);
    }
    return "";
  }

  public static func TestFamilyLookup() -> Void {
    let player: wref<PlayerPuppet> = GetPlayer(GetGameInstance());
    if !IsDefined(player) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Player not found (maybe you are not in-game).");
      return;
    }

    if !WeaponDetector.HasWeaponEquipped(player) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] No weapon detected yet. Equip any weapon and try again.");
      return;
    }

    let weaponItemID: ItemID = WeaponDetector.GetCurrentWeaponID(player);
    let variants: array<TweakDBID> = VariantFamilyResolver.GetFamilyVariants(weaponItemID);

    if ArraySize(variants) == 0 {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] TestFamilyLookup: no variants found.");
      return;
    }

    let i: Int32 = 0;
    while i < ArraySize(variants) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Variant " + ToString(i) + ": " + VariantFamilyResolver.GetVariantDisplayLabel(variants[i]));
      i += 1;
    }
  }

  // * повертає частину імені після токена родини: "Preset_Unity_Neon" -> "Neon"
  public static func GetVariantDisplayLabel(recordID: TweakDBID) -> String {
    let full: String = TDBID.ToStringDEBUG(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return full;
    }
    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];

    let familyToken: String = VariantFamilyResolver.ExtractFamilyToken(recordID);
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
