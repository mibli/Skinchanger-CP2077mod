// ============================================================
// Крок 2: Пошук "родини" скінів для поточної зброї ✅ ЗАВЕРШЕНО
// Файл кладеться в: r6/scripts/МійМод/Core/VariantFamilyResolver.reds
//
// Підтверджено практично на 8 різних моделях зброї (Unity, Carnage,
// Liberty, Achilles, Nue, Defender, Ajax, Nekomata) — деталі й історія
// дослідження в documentation_plan_v3.md, розділ 4, Крок 2.
//
// Чотири фільтри працюють разом:
//   1. appearanceResourceName має збігатись (базовий сигнал "та сама модель").
//   2. Ім'я запису має відповідати патерну "Preset_<родина>_..." з тим самим
//      токеном родини, що й у зброї в руках (відсіює ItemPass_*/Craftable_*/
//      VHard_50_*/чужу зброю, які теж мають той самий appearanceResourceName).
//   3. Тір рідкості (за останнім словом імені: Common/Uncommon/Rare/Epic/
//      Legendary) має збігатись — інакше один скін показувався б по 2-3 рази
//      (Maiko / Maiko_Epic / Maiko_Legendary — три різні TweakDB-записи).
//   4. Денай-список технічних токенів (Unbreakable/Retrofix/Left/Hand) —
//      спостережено наживо в UI-попапі, що ці суфікси плутають гравця поруч
//      зі справжніми скінами. Евристика, не гарантія — якщо колись знайдеться
//      легітимний скін з таким словом у назві, він теж відсіється помилково.
//      Сама зброя в руках ніколи не ховається зі свого ж списку (виняток).
//
// Відомі відкриті питання (не вирішувати тут, дивись documentation_plan_v3.md):
//   - Craftable_* зброя в руках — familyToken буде порожній (ExtractFamilyToken
//     вимагає префікс "Preset"), фільтр №2 пропускається, працює тільки
//     фільтр №1 — не тестовано окремо, можливо поверне забагато сміття.
//   - "_Stash"/"_Cutscene"/"_Scene"/"_Hologram" записи проходять усі фільтри,
//     невідомо чи це справжні скіни для гравця чи спеціальні контекстні
//     варіанти — перевірити практично на Кроці 3, не гадати.
// ============================================================

public class VariantFamilyResolver extends IScriptable {

  // Головна точка входу для інтеграції з UI (Крок 3) — приймає TweakDBID
  // напряму, бо UI референс-мода вже оперує baseId як рядком TweakDBID
  // (немає потреби збирати повний ItemID заради цього виклику).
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

        if !Equals(candidateAppearanceRes, "") && Equals(candidateAppearanceRes, baseAppearanceRes)
           && VariantFamilyResolver.MatchesFamilyToken(recordID, familyToken)
           && Equals(VariantFamilyResolver.ExtractRarityToken(recordID), baseRarity)
           && (Equals(TDBID.ToStringDEBUG(recordID), TDBID.ToStringDEBUG(weaponTDBID)) || !VariantFamilyResolver.IsKnownTechnicalVariant(recordID)) {
          ArrayPush(variants, recordID);
        }
      }
    }

    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found " + ToString(ArraySize(variants)) + " variants in family \"" + baseAppearanceRes + "\"");
    return variants;
  }

  // Зручна обгортка для викликів, де під рукою лише ItemID (напр. Крок 1).
  public static func GetFamilyVariants(weaponItemID: ItemID) -> array<TweakDBID> {
    return VariantFamilyResolver.GetFamilyVariantsByTDBID(ItemID.GetTDBID(weaponItemID));
  }

  // Токен родини для UI (напр. заголовок попапу "Unity variants").
  // Повертає повне ім'я запису, якщо токен родини не вдалось витягнути
  // (запис не відповідає патерну "Preset_X_Y").
  public static func GetFamilyLabel(weaponTDBID: TweakDBID) -> String {
    let token: String = VariantFamilyResolver.ExtractFamilyToken(weaponTDBID);
    if !Equals(token, "") {
      return token;
    }
    return VariantFamilyResolver.GetVariantDisplayLabel(weaponTDBID);
  }

  // Витягує тір рідкості з імені запису за останнім словом.
  // Повертає "" якщо останнє слово не входить у список відомих тірів —
  // це означає "базовий" тір (без суфікса рідкості в імені).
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
    let knownRarities: array<String> = ["Common", "Uncommon", "Rare", "Epic", "Legendary"];

    let i: Int32 = 0;
    while i < ArraySize(knownRarities) {
      if Equals(lastWord, knownRarities[i]) {
        return lastWord;
      }
      i += 1;
    }
    return "";
  }

  // Витягує "токен родини" з імені TweakDB-запису за патерном "Preset_X_...".
  // Напр. "Items.Preset_Carnage_Edgerunners" -> "Carnage".
  // Повертає "" якщо запис не відповідає патерну.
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

    return underscoreParts[1];
  }

  // Перевіряє, чи належить кандидат тій самій родині за іменем.
  // М'яка перевірка: familyToken має ЗУСТРІЧАТИСЬ серед частин імені
  // кандидата (не обов'язково на позиції [1]) — щоб не відсіювати
  // легітимні варіанти на кшталт "Preset_V_Unity" (токен "Unity" тут
  // на позиції [2], а не [1]).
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

  // ФІЛЬТР №4 (доданий після реального тесту UI, не гадання): суфікси
  // _Unbreakable, _Left_Hand, _Retrofix спостерігались наживо в попапі
  // мода поруч зі звичайними скінами (Neon/Military/Pimp) і, судячи з назв,
  // є технічними/службовими версіями (незламна для квестів, ліва рука для
  // NPC-моделей, виправлена версія бага), а не косметичним вибором для
  // гравця. Денай-список — евристика, не гарантія (як і фільтр №3).
  // ВИНЯТОК: якщо це сама зброя в руках — вона НІКОЛИ не ховається зі
  // свого ж списку варіантів, навіть якщо має технічний суфікс.
  private static func IsKnownTechnicalVariant(recordID: TweakDBID) -> Bool {
    let full: String = TDBID.ToStringDEBUG(recordID);
    let dotParts: array<String> = StrSplit(full, ".");
    if ArraySize(dotParts) == 0 {
      return false;
    }

    let nameOnly: String = dotParts[ArraySize(dotParts) - 1];
    let underscoreParts: array<String> = StrSplit(nameOnly, "_");
    let knownTechnicalTokens: array<String> = ["Unbreakable", "Retrofix", "Left", "Hand"];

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

  // Дістає значення поля appearanceResourceName з TweakDB-запису.
  private static func GetAppearanceResourceName(recordID: TweakDBID) -> String {
    let idString: String = TDBID.ToStringDEBUG(recordID);
    let fieldTDBID: TweakDBID = TDBID.Create(idString + ".appearanceResourceName");
    let value = TweakDBInterface.GetFlat(fieldTDBID);

    if IsDefined(value) {
      return ToString(value);
    }
    return "";
  }

  // ============================================================
  // Ручний виклик з CET-консолі: VariantFamilyResolver.TestFamilyLookup()
  // ============================================================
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

  // Людяна назва варіанту для UI — беремо частину імені запису ПІСЛЯ
  // токена родини (напр. "Preset_Unity_Neon_Unbreakable" з родиною "Unity"
  // -> "Neon Unbreakable", а не повний "Preset Unity Neon Unbreakable").
  // Якщо токен родини не витягнути (запис не відповідає патерну) —
  // fallback на повне ім'я запису, як і раніше.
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

    // Шукаємо позицію токена родини серед частин і беремо все, що йде ПІСЛЯ неї.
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
