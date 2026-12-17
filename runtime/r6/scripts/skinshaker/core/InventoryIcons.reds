// Look up the selected cosmetic record by the original inventory ItemID.
// No preview entity, Lua observer, record-name recovery or TweakDB mutation.
public abstract class SSInventoryIcons {
  private static func ForVariant(variant: TweakDBID) -> String {
    if !TDBID.IsValid(variant) || !IsDefined(TweakDBInterface.GetRecord(variant)) {
      return "";
    };
    let icon = TweakDBInterface.GetString(variant + t".iconPath", "");
    return Equals(icon, "None") ? "" : icon;
  }

  public static func ForItem(id: ItemID) -> String {
    if !ItemID.IsValid(id) || !IsDefined(GetPlayer(GetGameInstance())) {
      return "";
    };
    let weapons = SSRuntimeWeaponSystem.Get();
    if IsDefined(weapons) && weapons.HasPreferences() {
      let icon = SSInventoryIcons.ForVariant(weapons.Variant(id));
      if StrLen(icon) > 0 { return icon; };
    };
    let scopes = SSRuntimeScopeSystem.Get();
    if IsDefined(scopes) && scopes.HasPreferences() {
      return SSInventoryIcons.ForVariant(scopes.Variant(id));
    };
    return "";
  }
}

// Let the game's existing icon loader handle the asset. Only substitute the
// display path for this call; never leave the cosmetic path in recycled tile
// data, so clearing a preference naturally returns to the original icon.
@wrapMethod(InventoryItemDisplayController)
private final func UpdateIcon() -> Void {
  let icon = SSInventoryIcons.ForItem(this.itemData.ID);
  if StrLen(icon) == 0 {
    wrappedMethod();
    return;
  };
  let data = this.itemData;
  let original = data.IconPath;
  data.IconPath = icon;
  this.itemData = data;
  wrappedMethod();
  data = this.itemData;
  data.IconPath = original;
  this.itemData = data;
}
