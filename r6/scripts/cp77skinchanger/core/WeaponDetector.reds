@addField(PlayerPuppet)
public let m_wss_currentWeaponID: ItemID;

@addField(PlayerPuppet)
public let m_wss_hasWeapon: Bool;

public class WeaponDetector extends IScriptable {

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
}

@wrapMethod(PlayerPuppet)
protected cb func OnWeaponEquipEvent(event: ref<WeaponEquipEvent>) -> Bool {
  let item: wref<ItemObject> = event.item;
  if IsDefined(item) {
    this.m_wss_currentWeaponID = item.GetItemID();
    this.m_wss_hasWeapon = true;
  }
  return wrappedMethod(event);
}
