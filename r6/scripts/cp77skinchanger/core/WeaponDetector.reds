// Без "module" — клас лишається глобальним
// ============================================================
// Крок 1 (MVP): Визначення зброї в руках гравця
// Файл кладеться в: r6/scripts/cp77skinchanger/core/WeaponDetector.reds
// ============================================================

// Додаємо власні поля прямо на клас гравця
@addField(PlayerPuppet)
public let m_wss_currentWeaponID: ItemID;

@addField(PlayerPuppet)
public let m_wss_hasWeapon: Bool;

public class WeaponDetector extends IScriptable {

  // Ручний виклик з CET-консолі — показує останню відому зброю в руках.
  public static func LogEquippedWeapon() -> Void {
    let player: wref<PlayerPuppet> = GetPlayer(GetGameInstance());
    if !IsDefined(player) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Player not found (maybe you are not in-game).");
      return;
    }

    if !player.m_wss_hasWeapon {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] No weapon detected yet. Equip any weapon and try again.");
      return;
    }

    WeaponDetector.LogWeapon(player.m_wss_currentWeaponID, "Current weapon");
  }

  // Спільна функція логування
  public static func LogWeapon(itemID: ItemID, label: String) -> Void {
    let tweakDBID: TweakDBID = ItemID.GetTDBID(itemID);
    let displayName: String = WeaponDetector.GetItemDisplayName(tweakDBID);

    LogChannel(n"DEBUG", "[WeaponSkinSwapper] " + label + ": " + displayName);
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] TweakDBID (weapon type): " + TDBID.ToStringDEBUG(tweakDBID));
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] ItemID (specific instance): " + ToString(itemID));
  }

  // Дістає локалізовану назву предмета
  private static func GetItemDisplayName(tweakDBID: TweakDBID) -> String {
    let record: wref<Item_Record> = TweakDBInterface.GetItemRecord(tweakDBID);
    if IsDefined(record) {
      return GetLocalizedTextByKey(record.DisplayName());
    }
    return "Unknown weapon (TweakDB record not found)";
  }

  // ============================================================
  // Другий етап першого кроку - отримання списку скінів
  // ============================================================

  public static func GetWeaponSkinAppearances(weaponItemID: ItemID) -> array<String> {
    let skinAppearances: array<String> = [];

    // Отримуємо TweakDB ID для конкретної зброї
    let weaponTDBID = ItemID.GetTDBID(weaponItemID);
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Шукаємо скіни для зброї: " + TDBID.ToStringDEBUG(weaponTDBID));

    let weaponRecord = TweakDBInterface.GetItemRecord(weaponTDBID);
    if !IsDefined(weaponRecord) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Запис зброї не знайдено в TweakDB");
      return skinAppearances;
    }

    let weaponTypeName = TDBID.ToStringDEBUG(weaponTDBID);
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Weapon type name: " + weaponTypeName);

    // 1. Перебір усіх записів зброї (тільки для дебагу!)
    let itemRecords = TweakDBInterface.GetRecords(n"Weapon_Record");

    for record in itemRecords {
      if IsDefined(record) {
        let recordID = record.GetID();
        let idString = TDBID.ToStringDEBUG(recordID);

        let appNameTDBID = TDBID.Create(idString + ".appearanceName");
        let appearanceName = TweakDBInterface.GetFlat(appNameTDBID);
        if IsDefined(appearanceName) {
          LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found appearance: " + ToString(appearanceName));
          ArrayPush(skinAppearances, ToString(appearanceName));
        }

        let skinTDBID = TDBID.Create(idString + ".skin");
        let skinField = TweakDBInterface.GetFlat(skinTDBID);
        if IsDefined(skinField) {
          LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found skin: " + ToString(skinField));
          ArrayPush(skinAppearances, ToString(skinField));
        }
      }
    }

    // 2. Додатковий пошук через Item_Record (тільки для дебагу!)
    let allItemRecords = TweakDBInterface.GetRecords(n"Item_Record");
    
    for record in allItemRecords {
      if IsDefined(record) {
        let recordID = record.GetID();
        let idString = TDBID.ToStringDEBUG(recordID);
        
        let isSkinTDBID = TDBID.Create(idString + ".isSkin");

        if TweakDBInterface.GetBool(isSkinTDBID, false) {
          let nameTDBID = TDBID.Create(idString + ".name");
          let skinNameFlat = TweakDBInterface.GetFlat(nameTDBID);
          
          if IsDefined(skinNameFlat) {
            let skinName: String = ToString(skinNameFlat);
            ArrayPush(skinAppearances, skinName);
          }
        }
      }
    }

    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Found " + ToString(ArraySize(skinAppearances)) + " appearances");
    return skinAppearances;
  }

  // Функція, яка видає інформацію про скіни в зручному форматі
  public static func GetWeaponAppearanceInfo(weaponItemID: ItemID) -> String {
    let appearances = WeaponDetector.GetWeaponSkinAppearances(weaponItemID);

    if ArraySize(appearances) == 0 {
      return "No custom appearances found for this weapon type";
    }

    let info = "Available appearances for weapon (" + TDBID.ToStringDEBUG(ItemID.GetTDBID(weaponItemID)) + "): ";

    let i = 0;
    while i < ArraySize(appearances) {
      if i > 0 {
        info = info + ", ";
      }
      info = info + appearances[i];
      i += 1; 
    }

    return info;
  }

  // Тестувальний метод для перевірки функціональності скінів
  public static func TestSkinAppearances() -> Void {
    let player: wref<PlayerPuppet> = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !player.m_wss_hasWeapon {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] No weapon found for skin test");
      return;
    }

    let appearances = WeaponDetector.GetWeaponSkinAppearances(player.m_wss_currentWeaponID);
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] Test results: " + WeaponDetector.GetWeaponAppearanceInfo(player.m_wss_currentWeaponID));
  }
} // КІНЕЦЬ КЛАСУ WeaponDetector

// ============================================================
// ХУКИ (повинні бути за межами класу)
// ============================================================

// Хук на подію екіпірування зброї
@wrapMethod(PlayerPuppet)
protected cb func OnWeaponEquipEvent(event: ref<WeaponEquipEvent>) -> Bool {
  let item: wref<ItemObject> = event.item;
  if IsDefined(item) {
    this.m_wss_currentWeaponID = item.GetItemID();
    this.m_wss_hasWeapon = true;
    WeaponDetector.LogWeapon(this.m_wss_currentWeaponID, "Weapon equipped");
  }
  return wrappedMethod(event);
}