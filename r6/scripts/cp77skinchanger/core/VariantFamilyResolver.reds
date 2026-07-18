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
  public static func GetFamilyVariants(weaponItemID: ItemID) -> array<TweakDBID> {
    let variants: array<TweakDBID> = [];

    let weaponTDBID: TweakDBID = ItemID.GetTDBID(weaponItemID);
    let baseAppearanceRes: String = VariantFamilyResolver.GetAppearanceResourceName(weaponTDBID);

    if Equals(baseAppearanceRes, "") {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] appearanceResourceName not found for " + TDBID.ToStringDEBUG(weaponTDBID) + " - either the Step 2 hypothesis doesn't hold for this weapon, or the field name is wrong.");
      return variants;
    }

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

        if !Equals(candidateAppearanceRes, "") && Equals(candidateAppearanceRes, baseAppearanceRes) {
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
