// Cosmetic weapon preferences keyed by the original full weapon ItemID.
// Separate from scope preferences so moving an attachment does not change the gun.
// No new item record is installed.
public class SCPRuntimeWeaponSystem extends ScriptableSystem {
  private persistent let m_weapons: array<ItemID>;
  private persistent let m_looks: array<CName>;
  private persistent let m_variants: array<TweakDBID>;

  public static func Get() -> ref<SCPRuntimeWeaponSystem> {
    return GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"SCPRuntimeWeaponSystem") as SCPRuntimeWeaponSystem;
  }

  private func Find(id: ItemID) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_weapons) {
      if this.m_weapons[i] == id { return i; }
      i += 1;
    };
    return -1;
  }

  public func HasPreferences() -> Bool {
    return ArraySize(this.m_weapons) > 0;
  }

  public func Remember(id: ItemID, look: CName, variant: TweakDBID) -> Bool {
    if !ItemID.IsValid(id) || Equals(look, n"") || !TDBID.IsValid(variant) {
      return false;
    };
    let i = this.Find(id);
    if i < 0 {
      ArrayPush(this.m_weapons, id);
      ArrayPush(this.m_looks, look);
      ArrayPush(this.m_variants, variant);
    } else {
      this.m_looks[i] = look;
      this.m_variants[i] = variant;
    };
    return true;
  }

  public func Variant(id: ItemID) -> TweakDBID {
    let i = this.Find(id);
    if i >= 0 { return this.m_variants[i]; };
    return t"";
  }

  public func Look(id: ItemID) -> CName {
    let i = this.Find(id);
    if i >= 0 && IsDefined(TweakDBInterface.GetRecord(this.m_variants[i])) {
      return this.m_looks[i];
    };
    return n"";
  }

  public func LookName(id: ItemID) -> String {
    let look = this.Look(id);
    return Equals(look, n"") ? "" : NameToString(look);
  }

  public func VariantName(id: ItemID) -> String {
    return TDBID.ToStringDEBUG(this.Variant(id));
  }

  public func Forget(id: ItemID) -> Void {
    let i = this.Find(id);
    if i >= 0 {
      ArrayErase(this.m_weapons, i);
      ArrayErase(this.m_looks, i);
      ArrayErase(this.m_variants, i);
    };
  }
}
