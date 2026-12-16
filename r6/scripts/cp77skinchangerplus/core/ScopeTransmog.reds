// Cosmetic preferences only. No replacement item is written into the inventory.
// Store the original scope instance ID, not the weapon ID: moving an attachment
// to another gun should carry its finish with it.
public class SCPRuntimeScopeSystem extends ScriptableSystem {
  private persistent let m_scopes: array<ItemID>;
  private persistent let m_looks: array<CName>;
  private persistent let m_variants: array<TweakDBID>;

  public static func Get() -> ref<SCPRuntimeScopeSystem> {
    return GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"SCPRuntimeScopeSystem") as SCPRuntimeScopeSystem;
  }

  private func Find(id: ItemID) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_scopes) {
      if this.m_scopes[i] == id { return i; }
      i += 1;
    };
    return -1;
  }

  public func HasPreferences() -> Bool {
    return ArraySize(this.m_scopes) > 0;
  }

  public func Remember(id: ItemID, look: CName, variant: TweakDBID) -> Bool {
    if !ItemID.IsValid(id) || Equals(look, n"") || !TDBID.IsValid(variant) {
      return false;
    };
    let i = this.Find(id);
    if i < 0 {
      ArrayPush(this.m_scopes, id);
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
      ArrayErase(this.m_scopes, i);
      ArrayErase(this.m_looks, i);
      ArrayErase(this.m_variants, i);
    };
  }
}
