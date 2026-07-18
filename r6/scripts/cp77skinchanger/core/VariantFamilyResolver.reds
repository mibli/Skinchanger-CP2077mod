// ============================================================
// Крок 2: Пошук "родини" скінів для поточної зброї
// Файл кладеться в: r6/scripts/МійМод/Core/VariantFamilyResolver.reds
//
// ⚠️ ГІПОТЕЗА, ЩО ПОТРЕБУЄ ПЕРЕВІРКИ (розділ 5 документації):
// припущення, що appearanceResourceName унікальний для "родини"
// скінів і однаковий всередині неї, підтверджено ПОКИ ЩО лише
// на одному прикладі (Unity). Перед тим, як довіряти логіці
// нижче — відкрий WolvenKit Tweak Browser, візьми 2-3 різні
// моделі зброї (не Unity) і звір значення appearanceResourceName
// в межах кожної родини й між родинами.
//
// ✅ НАЗВА ПОЛЯ підтверджена вручну в WolvenKit (Records-панель):
// "appearanceResourceName" на Items.Preset_Unity_Default дійсно
// дорівнює "Preset_V_Unity" — той самий рядок, що й виводив CET-лог.
// Проблема була в іншому — див. нижче про клас запису.
//
// Якщо колись на іншій зброї цей підхід дасть збій — запасний
// варіант ключа групування: поле "friendlyName" (напр.
// "w_handgun_constitutional_unity") — теж спільне для всієї
// родини скінів, але поки не використовується.
//
// Довідково, як перевіряти поля вручну через Dump() в CET:
//
//   dmp = Dump(record, false)
//   dmpstr = tostring(dmp)
//   for line in dmpstr:gmatch("[^\n]+") do
//     if line:find("appearance") then print(line) end
//   end
//
// Пам'ятай застереження з документації: Dump() бачить і приватні
// native-поля через Lua-рефлексію, але не все звідти доступне
// з redscript — перевіряй реальною спробою компіляції.
// ============================================================

public class VariantFamilyResolver extends IScriptable {

  // Повертає TweakDBID усіх варіантів зброї з тієї ж родини,
  // що й задана зброя (включно з нею самою).
  //
  // ФІЛЬТР №2 (доданий після практичної перевірки на 3 моделях зброї):
  // сам по собі збіг appearanceResourceName ловить забагато стороннього —
  // ItemPass_*, Craftable_*, VHard_50_*/Weak_20_* (лут-таблиці складності
  // NPC), і навіть повністю чужу зброю (Preset_Psycho_* потрапляв у список
  // Carnage). Тому додатково перевіряємо, що ім'я запису відповідає
  // патерну "Preset_<токен родини>_..." — токен дістаємо з імені САМОЇ
  // зброї в руках, а не з appearanceResourceName.
  //
  // ФІЛЬТР №3 (тір рідкості): один і той самий "скін" в грі існує як
  // ОКРЕМИЙ TweakDB-запис для кожного тіру рідкості (Preset_Nue_Maiko,
  // Preset_Nue_Maiko_Epic, Preset_Nue_Maiko_Legendary — три різні записи,
  // не варіації одного). Поле "quality" в TweakDB тут НЕ допомагає —
  // перевірено вручну в WolvenKit: воно показує "Quality.Random" в
  // ОБОХ записах однаково, це, судячи з усього, налаштування рандомізації
  // при спавні в лут-таблиці, а не фіксований тір самого запису.
  // Тому визначаємо тір так само, як родину — за іменем запису (костиль,
  // але working): якщо останнє слово в імені — один з відомих тірів,
  // це і є тір; інакше вважаємо "базовий" (без суфікса) тір.
  public static func GetFamilyVariants(weaponItemID: ItemID) -> array<TweakDBID> {
    let variants: array<TweakDBID> = [];

    let weaponTDBID: TweakDBID = ItemID.GetTDBID(weaponItemID);
    let baseAppearanceRes: String = VariantFamilyResolver.GetAppearanceResourceName(weaponTDBID);

    if Equals(baseAppearanceRes, "") {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] appearanceResourceName not found for " + TDBID.ToStringDEBUG(weaponTDBID) + " - either the Step 2 hypothesis doesn't hold for this weapon, or the field name is wrong.");
      return variants;
    }

    // Токен родини з імені самої зброї в руках (напр. "Preset_Carnage_Edgerunners" -> "Carnage").
    // Якщо зброя не відповідає патерну "Preset_X_Y" — токен порожній, і фільтр №2
    // просто не застосовується (fallback лише на appearanceResourceName, як і раніше;
    // це відомий відкритий кейс з розділу 5 документації).
    let familyToken: String = VariantFamilyResolver.ExtractFamilyToken(weaponTDBID);

    // Тір рідкості поточної зброї (напр. "Epic", "Legendary", або "" якщо базовий).
    let baseRarity: String = VariantFamilyResolver.ExtractRarityToken(weaponTDBID);

    // Підтверджено в WolvenKit (Records-панель, заголовок над полями
    // запису): реальний клас — "gamedataWeaponItem_Record", не
    // "Weapon_Record". Останній або не існує як точна назва класу,
    // або повертає інший (абстрактний/батьківський) набір записів.
    let allWeaponRecords = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");
    let baseIdString: String = TDBID.ToStringDEBUG(weaponTDBID);

    // --- ДІАГНОСТИКА (тимчасово, прибрати після знаходження причини) ---
    LogChannel(n"DEBUG", "[WeaponSkinSwapper][DIAG] gamedataWeaponItem_Record scanned: " + ToString(ArraySize(allWeaponRecords)));
    let nonEmptyCount: Int32 = 0;
    let selfFound: Bool = false;
    // --- /ДІАГНОСТИКА ---

    for record in allWeaponRecords {
      if IsDefined(record) {
        let recordID: TweakDBID = record.GetID();
        let candidateAppearanceRes: String = VariantFamilyResolver.GetAppearanceResourceName(recordID);

        // --- ДІАГНОСТИКА ---
        if !Equals(candidateAppearanceRes, "") {
          nonEmptyCount += 1;
        }
        if Equals(TDBID.ToStringDEBUG(recordID), baseIdString) {
          selfFound = true;
          LogChannel(n"DEBUG", "[WeaponSkinSwapper][DIAG] Self-record found in scan. Its appearanceResourceName = \"" + candidateAppearanceRes + "\" (base = \"" + baseAppearanceRes + "\").");
        }
        // --- /ДІАГНОСТИКА ---

        if !Equals(candidateAppearanceRes, "") && Equals(candidateAppearanceRes, baseAppearanceRes)
           && VariantFamilyResolver.MatchesFamilyToken(recordID, familyToken)
           && Equals(VariantFamilyResolver.ExtractRarityToken(recordID), baseRarity) {
          ArrayPush(variants, recordID);
        }
      }
    }

    // --- ДІАГНОСТИКА ---
    LogChannel(n"DEBUG", "[WeaponSkinSwapper][DIAG] Records with non-empty appearanceResourceName: " + ToString(nonEmptyCount));
    LogChannel(n"DEBUG", "[WeaponSkinSwapper][DIAG] Self-record was found in gamedataWeaponItem_Record scan: " + ToString(selfFound));
    // --- /ДІАГНОСТИКА ---

    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found " + ToString(ArraySize(variants)) + " variants in family \"" + baseAppearanceRes + "\"");
    return variants;
  }

  // Витягує тір рідкості з імені запису за останнім словом (костиль,
  // задокументований вище над GetFamilyVariants). Повертає "" якщо
  // останнє слово не входить у список відомих тірів — це означає
  // "базовий" тір (без суфікса рідкості в імені).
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
  // Повертає "" якщо запис не відповідає патерну (не починається з "Preset_"
  // або має менше 2 частин після розбиття по "_") — це навмисно, щоб не
  // вигадувати токен там, де його немає.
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
  // кандидата (не обов'язково на позиції [1]) — це потрібно, щоб не
  // відсіювати легітимні варіанти на кшталт "Preset_V_Unity" (токен
  // "Unity" тут на позиції [2], а не [1]).
  // Якщо familyToken порожній (базова зброя сама не відповідає патерну) —
  // фільтр пропускається (повертає true), fallback лише на appearanceResourceName.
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

  // Дістає значення поля appearanceResourceName з TweakDB-запису.
  // ⚠️ Назва flat-поля — припущення, звір з WolvenKit/Dump().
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
  // Ручний виклик з CET-консолі (GetFamilyVariants приймає ItemID,
  // яку незручно зібрати руками в Lua — ця обгортка сама бере
  // поточну зброю гравця і логує результат).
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
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] TestFamilyLookup: no variants found (check the appearanceResourceName field name).");
      return;
    }

    let i: Int32 = 0;
    while i < ArraySize(variants) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Variant " + ToString(i) + ": " + VariantFamilyResolver.GetVariantDisplayLabel(variants[i]));
      i += 1;
    }
  }

  // Людяна назва варіанту для UI — беремо хвіст імені запису
  // після останньої крапки (напр. "Items.Preset_Unity_Neon" -> "Neon").
  // Це проста евристика, а не гарантований контракт іменування —
  // для запису без "родинного" суфікса поверне ціле ім'я запису.
  public static func GetVariantDisplayLabel(recordID: TweakDBID) -> String {
    let full: String = TDBID.ToStringDEBUG(recordID);
    let parts: array<String> = StrSplit(full, ".");
    if ArraySize(parts) > 0 {
      return parts[ArraySize(parts) - 1];
    }
    return full;
  }
}
