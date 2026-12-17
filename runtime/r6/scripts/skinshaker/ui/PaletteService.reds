// The menu passes actual ItemIDs, never a slot index or a record-name guess.
public class SSPaletteCommand extends IScriptable {
  public let weapon: ItemID;
  public let scope: ItemID;
  public let isScope: Bool;
  public let target: String;
}

public class SSPaletteService extends ScriptableService {
  private let m_ready: Bool;
  private let m_pending: ref<SSPaletteCommand>;
  private let m_popup: wref<SSPalettePopup>;
  private let m_retired: ref<SSPalettePopup>;
  private let m_primaryDiagnostic: String;
  private let m_secondaryDiagnostic: String;

  public static func Get() -> ref<SSPaletteService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SSPaletteService") as SSPaletteService;
  }

  public func SetReady(ready: Bool) -> Void {
    this.m_ready = ready;
    if !ready {
      this.m_pending = null;
      this.ClosePopup();
      this.CleanupRetired();
    };
  }

  public func IsReady() -> Bool { return this.m_ready; }
  public func CanOpen() -> Bool { return this.m_ready && !IsDefined(this.m_popup) && !IsDefined(this.m_retired) && !IsDefined(this.m_pending); }
  public func SetPopup(popup: wref<SSPalettePopup>) -> Void { this.m_popup = popup; }
  public func GetPopup() -> wref<SSPalettePopup> { return this.m_popup; }
  public func ClearPopup(popup: wref<SSPalettePopup>) -> Void {
    if Equals(this.m_popup, popup) { this.m_popup = null; };
  }

  // Retire the UI immediately, but detach its widget after the pointer
  // callback has unwound (the existing CET tick calls Take every frame).
  public func Retire(popup: ref<SSPalettePopup>) -> Void {
    if Equals(this.m_popup, popup) {
      this.m_popup = null;
      this.m_retired = popup;
    };
  }

  private func CleanupRetired() -> Void {
    if IsDefined(this.m_retired) {
      let popup = this.m_retired;
      this.m_retired = null;
      popup.Destroy();
    };
  }

  public func ClosePopup() -> Void {
    if IsDefined(this.m_popup) { this.m_popup.Close(); };
  }

  public func ValidatePopup() -> Void {
    if IsDefined(this.m_popup) && !this.m_popup.MatchesOwner() { this.m_popup.Close(); };
  }

  public func SetDiagnostics(secondary: Bool, status: String) -> Void {
    if secondary { this.m_secondaryDiagnostic = status; } else { this.m_primaryDiagnostic = status; };
  }

  public func Diagnostics() -> String {
    return "Primary: " + this.m_primaryDiagnostic + "\nSecondary: " + this.m_secondaryDiagnostic;
  }

  public func Queue(command: ref<SSPaletteCommand>) -> Bool {
    if !this.m_ready || !IsDefined(command) || IsDefined(this.m_pending) { return false; };
    this.m_pending = command;
    return true;
  }

  public func Refresh(command: ref<SSPaletteCommand>) -> Void {
    let host = SSSelectionService.Get();
    if IsDefined(host) {
      let controller = host.GetItemModeController();
      if IsDefined(controller) { controller.SSRefreshPaletteItem(command); };
    };
  }

  public func Take() -> ref<SSPaletteCommand> {
    this.CleanupRetired();
    let command = this.m_pending;
    this.m_pending = null;
    return command;
  }
}

public abstract class SSPaletteItems {
  public static func Equipped(id: ItemID) -> Bool {
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !ItemID.IsValid(id) { return false; };
    let data = EquipmentSystem.GetData(player);
    return IsDefined(data) && data.IsEquipped(id);
  }

  public static func WeaponOptions(id: ItemID) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    if !SSPaletteItems.Equipped(id) { return result; };
    let base = SSRecordNames.Of(ItemID.GetTDBID(id));
    result = SSInventoryVariants.GetVariants(base);
    if ArraySize(result) == 0 { result = SSInventoryVariants.GetIconicVariants(base); };
    return result;
  }

  // Read the live attachment through the actual slot data; never use the
  // hovered tile or a same-model substitute. Ambiguous results are rejected.
  public static func Scope(data: InventoryItemData) -> ItemID {
    let empty: ItemID;
    let result: ItemID;
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !SSPaletteItems.Equipped(data.ID) { return empty; };
    let ts = GameInstance.GetTransactionSystem(GetGameInstance());
    if !IsDefined(ts) { return empty; };
    let weapon = ts.GetItemData(player, data.ID);
    if !IsDefined(weapon) { return empty; };
    let part: InnerItemData;
    let id: ItemID;
    let slot: TweakDBID;
    for attachment in InventoryItemData.GetAttachments(data) {
      if IsDefined(attachment) {
        slot = attachment.SlotID;
        if StrContains(StrLower(TDBID.ToStringDEBUG(slot)), "scope") && weapon.HasPartInSlot(slot) {
          weapon.GetItemPart(part, slot);
          id = InnerItemData.GetItemID(part);
          if ItemID.IsValid(id) && StrBeginsWith(SSRecordNames.Of(ItemID.GetTDBID(id)), "Items.w_att_scope_") {
            if ItemID.IsValid(result) { return empty; };
            result = id;
          };
        };
      };
    };
    return result;
  }

  public static func ScopeOptions(id: ItemID) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    if ItemID.IsValid(id) {
      return SSInventoryVariants.GetScopeVariants(SSRecordNames.Of(ItemID.GetTDBID(id)));
    };
    return result;
  }
}
