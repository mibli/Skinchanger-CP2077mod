// Look up the selected cosmetic record by the original inventory ItemID.
// No preview entity, Lua observer, record-name recovery or TweakDB mutation.
public abstract class SSInventoryIcons {
  private static func ForVariant(variant: TweakDBID) -> String {
    if !TDBID.IsValid(variant) || !IsDefined(TweakDBInterface.GetRecord(variant)) {
      return "";
    };
    let icon = TweakDBInterface.GetString(variant + t".iconPath", "");
    if StrLen(icon) == 0 || Equals(icon, "None") {
      let rec = TweakDBInterface.GetItemRecord(variant);
      if IsDefined(rec) {
        icon = UIInventoryItemsManager.ResolveItemIconName(variant, rec, GetPlayer(GetGameInstance()));
      };
    };
    if StrLen(icon) == 0 || Equals(icon, "None") { return ""; };
    // ResolveItemIconName returns a qualified UIIcon record name, whereas
    // both inventory icon-path APIs expect the unqualified suffix. Validate
    // through the typed record before handing that suffix to the native
    // async loader. Never resolve a TweakDBID back to a name.
    let qualified = StrBeginsWith(icon, "UIIcon.") ? icon : "UIIcon." + icon;
    let record = TweakDBInterface.GetUIIconRecord(TDBID.Create(qualified));
    if !IsDefined(record) || !ResRef.IsValid(record.AtlasResourcePath()) || Equals(record.AtlasPartName(), n"") { return ""; };
    if StrBeginsWith(icon, "UIIcon.") {
      return StrMid(icon, StrLen("UIIcon."), StrLen(icon) - StrLen("UIIcon."));
    };
    return icon;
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

  // Copy the display struct only. The original gameItemData and item record
  // are never changed, so the normal UI construction path owns the icon.
  public static func Apply(data: InventoryItemData) -> InventoryItemData {
    let result = data;
    let icon = SSInventoryIcons.ForItem(result.ID);
    if StrLen(icon) > 0 {
      result.IconPath = icon;
    };
    return result;
  }
}

// Supply the selected icon when the legacy inventory display data is built,
// rather than temporarily replacing a field during asynchronous icon loading.
@wrapMethod(InventoryDataManagerV2)
private final func GetInventoryItemDataInternal(owner: wref<GameObject>, itemData: wref<gameItemData>, opt itemRecord: wref<Item_Record>) -> InventoryItemData {
  let data = wrappedMethod(owner, itemData, itemRecord);
  return SSInventoryIcons.Apply(data);
}

// Fitted scopes use their own inventory item instance, not the parent weapon.
@wrapMethod(InventoryDataManagerV2)
private final func GetPartInventoryItemData(owner: wref<GameObject>, innerItemData: InnerItemData, opt parentItemData: wref<gameItemData>) -> InventoryItemData {
  let data = wrappedMethod(owner, innerItemData, parentItemData);
  return SSInventoryIcons.Apply(data);
}

// Newer UI inventory items supply their icon directly. Resolve on request so
// changing or clearing the preference does not cache a cosmetic path here.
@wrapMethod(UIInventoryItem)
public final func GetIconPath() -> String {
  let icon = SSInventoryIcons.ForItem(this.ID);
  if StrLen(icon) > 0 { return icon; };
  return wrappedMethod();
}
