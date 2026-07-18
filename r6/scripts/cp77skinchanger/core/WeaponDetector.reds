// Без "module" — клас лишається глобальним
// ============================================================
// Крок 1 (MVP): Визначення зброї в руках гравця
// Файл кладеться в: r6/scripts/МійМод/Core/WeaponDetector.reds
//
// v2: прибрано методи пошуку скінів (GetWeaponSkinAppearances /
// GetWeaponAppearanceInfo / TestSkinAppearances з OLD-версії) —
// підхід через перебір flat-полів .appearanceName/.skin/.isSkin
// виявився хибним (ці поля майже завжди порожні у TweakDB).
// Пошук "родини" скінів тепер робить VariantFamilyResolver.reds
// через appearanceResourceName (див. Крок 2 в документації).
// ============================================================

// Власні поля прямо на класі гравця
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
  public static func GetItemDisplayName(tweakDBID: TweakDBID) -> String {
    let record: wref<Item_Record> = TweakDBInterface.GetItemRecord(tweakDBID);
    if IsDefined(record) {
      return GetLocalizedTextByKey(record.DisplayName());
    }
    return "Unknown weapon (TweakDB record not found)";
  }

  // ============================================================
  // Публічні геттери для інших модулів (VariantFamilyResolver,
  // WeaponSwapService тощо) — щоб не лізти напряму в приватний
  // стан гравця з іншого файлу.
  // ============================================================

  public static func GetCurrentWeaponID(player: wref<PlayerPuppet>) -> ItemID {
    if IsDefined(player) && player.m_wss_hasWeapon {
      return player.m_wss_currentWeaponID;
    }
    let empty: ItemID;
    return empty;
  }

  public static func HasWeaponEquipped(player: wref<PlayerPuppet>) -> Bool {
    return IsDefined(player) && player.m_wss_hasWeapon;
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
