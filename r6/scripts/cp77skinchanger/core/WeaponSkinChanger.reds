import Codeware.UI.*
import RedFileSystem.*

class WSSVariantOption extends IScriptable {
  public let id: String;
  public let label: String;

  public static func Create(id: String, label: String) -> ref<WSSVariantOption> {
    let self = new WSSVariantOption();
    self.id = id;
    self.label = label;
    return self;
  }
}

abstract class WSSUILabels {
  public static func CurrentVariantSuffix(isCrafted: Bool) -> String {
    if isCrafted {
      return WSSLocalization.Text("popup.suffix_crafted_base");
    }

    return WSSLocalization.Text("popup.suffix_current_reroll");
  }
}

abstract class WSSInventoryVariants {
  public static func IsCraftableBaseID(baseId: String) -> Bool {
    return StrLen(baseId) > StrLen("Items.Craftable_") && StrCmp(StrMid(baseId, 0, StrLen("Items.Craftable_")), "Items.Craftable_") == 0;
  }

  public static func EndsWith(text: String, suffix: String) -> Bool {
    let textLen = StrLen(text);
    let suffixLen = StrLen(suffix);
    if suffixLen == 0 || textLen < suffixLen {
      return false;
    }

    return StrCmp(StrMid(text, textLen - suffixLen, suffixLen), suffix) == 0;
  }

  public static func PrettifyVariantSuffix(suffix: String) -> String {
    return StrReplace(suffix, "_", " ");
  }

  // ============================================================
  // ЗАМІНЕНО: раніше тут був перебір захардкодженого списку суфіксів
  // (GetVariantSuffixes) з перевіркою "чи існує такий запис" —
  // працювало тільки для зброї, що збігається з патерном іменування
  // CDPR, і не бачило кастомних скінів спільноти.
  //
  // Тепер варіанти беруться з VariantFamilyResolver.GetFamilyVariantsByTDBID —
  // реального сканування TweakDB за appearanceResourceName + токен родини +
  // тір рідкості (три фільтри, підтверджено на 8 моделях зброї,
  // деталі в documentation_plan_v3.md, розділ 4, Крок 2).
  // ============================================================
  public static func GetVariants(baseId: String) -> array<ref<WSSVariantOption>> {
    let variants: array<ref<WSSVariantOption>>;
    let weaponTDBID: TweakDBID = TDBID.Create(baseId);
    let recordIDs: array<TweakDBID> = VariantFamilyResolver.GetFamilyVariantsByTDBID(weaponTDBID);
    let i = 0;

    while i < ArraySize(recordIDs) {
      let candidateId: String = TDBID.ToStringDEBUG(recordIDs[i]);
      let candidateLabel: String = WSSInventoryVariants.PrettifyVariantSuffix(VariantFamilyResolver.GetVariantDisplayLabel(recordIDs[i]));
      ArrayPush(variants, WSSVariantOption.Create(candidateId, candidateLabel));
      i += 1;
    }

    return variants;
  }

  // Людяна назва родини зброї для заголовку попапу — тепер через
  // VariantFamilyResolver.GetFamilyLabel замість старого GetVariantFamilyID.
  public static func GetModelLabel(baseId: String) -> String {
    let weaponTDBID: TweakDBID = TDBID.Create(baseId);
    return WSSInventoryVariants.PrettifyVariantSuffix(VariantFamilyResolver.GetFamilyLabel(weaponTDBID));
  }

  // Поточний варіант — оскільки GetFamilyVariantsByTDBID завжди включає
  // саму зброю в руках (задокументовано в VariantFamilyResolver), у типовому
  // випадку baseId вже присутній у списку варіантів, і саме він і є "поточним".
  // Виняток — крафтована зброя (Craftable_*), чий власний запис може не
  // потрапити в Preset_-родину; тоді пробуємо "_Default", інакше перший-ліпший.
  public static func GetCurrentVariantID(baseId: String) -> String {
    let variants: array<ref<WSSVariantOption>> = WSSInventoryVariants.GetVariants(baseId);
    let i = 0;

    while i < ArraySize(variants) {
      if StrCmp(variants[i].id, baseId) == 0 {
        return baseId;
      }
      i += 1;
    }

    i = 0;
    while i < ArraySize(variants) {
      if WSSInventoryVariants.EndsWith(variants[i].id, "_Default") {
        return variants[i].id;
      }
      i += 1;
    }

    if ArraySize(variants) > 0 {
      return variants[0].id;
    }

    return "";
  }
}

abstract class WSSAttachmentInspector {
  public static func IsPreservedScopeWeapon(baseId: String) -> Bool {
    let lowerBaseId = StrLower(baseId);
    return StrContains(lowerBaseId, "preset_grad_") || StrContains(lowerBaseId, "preset_nekomata_");
  }

  public static func IsPreservedAttachment(baseId: String, slotId: TweakDBID, partId: ItemID) -> Bool {
    let slotName: String;
    let partName: String;

    if !WSSAttachmentInspector.IsPreservedScopeWeapon(baseId) || !ItemID.IsValid(partId) {
      return false;
    }

    if TDBID.IsValid(slotId) {
      slotName = StrLower(TDBID.ToStringDEBUG(slotId));
    } else {
      slotName = "";
    }

    partName = StrLower(TDBID.ToStringDEBUG(ItemID.GetTDBID(partId)));
    return StrContains(slotName, "scope") || StrContains(slotName, "weaponright") || StrContains(partName, "scope");
  }

  public static func IsBlockingSlot(slotId: TweakDBID) -> Bool {
    let slotName: String;

    if !TDBID.IsValid(slotId) {
      return false;
    }

    slotName = StrLower(TDBID.ToStringDEBUG(slotId));
    if StrContains(slotName, "weaponmod") {
      return false;
    }

    return StrContains(slotName, "scope") || StrContains(slotName, "muzzle") || StrContains(slotName, "silencer") || StrContains(slotName, "powermodule") || StrContains(slotName, "weaponright");
  }

  public static func IsBlockingPart(baseId: String, slotId: TweakDBID, partId: ItemID, partTags: array<CName>) -> Bool {
    let partName: String;

    if !ItemID.IsValid(partId) {
      return false;
    }

    if WSSAttachmentInspector.IsPreservedAttachment(baseId, slotId, partId) {
      return false;
    }

    partName = StrLower(TDBID.ToStringDEBUG(ItemID.GetTDBID(partId)));
    if !WSSAttachmentInspector.IsBlockingSlot(slotId) && !StrContains(partName, "scope") && !StrContains(partName, "muzzle") && !StrContains(partName, "silencer") {
      return false;
    }

    return ArrayContains(partTags, n"Retrievable") || StrContains(partName, "scope") || StrContains(partName, "muzzle") || StrContains(partName, "silencer");
  }

  public static func HasInstalledBlockingAttachments(baseId: String, itemData: InventoryItemData) -> Bool {
    let gi = GetGameInstance();
    let player: ref<PlayerPuppet>;
    let transactionSystem: wref<TransactionSystem>;
    let itemId = InventoryItemData.GetID(itemData);
    let weaponData: wref<gameItemData>;
    let attachments: array<ref<InventoryItemAttachments>>;
    let slotId: TweakDBID;
    let innerPart: InnerItemData;
    let innerPartID: ItemID;
    let partTags: array<CName>;
    let i = 0;

    if !ItemID.IsValid(itemId) {
      return false;
    }

    player = GetPlayer(gi);
    if !IsDefined(player) {
      return false;
    }

    transactionSystem = GameInstance.GetTransactionSystem(gi);
    if !IsDefined(transactionSystem) {
      return false;
    }

    weaponData = transactionSystem.GetItemData(player, itemId);
    if !IsDefined(weaponData) {
      return false;
    }

    attachments = InventoryItemData.GetAttachments(itemData);
    while i < ArraySize(attachments) {
      slotId = attachments[i].SlotID;
      if WSSAttachmentInspector.IsBlockingSlot(slotId) && weaponData.HasPartInSlot(slotId) {
        weaponData.GetItemPart(innerPart, slotId);
        innerPartID = InnerItemData.GetItemID(innerPart);
        if ItemID.IsValid(innerPartID) {
          partTags = InnerItemData.GetStaticData(innerPart).Tags();
          if WSSAttachmentInspector.IsBlockingPart(baseId, slotId, innerPartID, partTags) {
            return true;
          }
        }
      }
      i += 1;
    }

    return false;
  }
}

class WSSSelectionService extends ScriptableService {
  private let m_itemKey: String;
  private let m_baseId: String;
  private let m_modelLabel: String;
  private let m_isSupported: Bool;
  private let m_hasBlockingAttachments: Bool;
  private let m_isCrafted: Bool;
  private let m_currentVariantId: String;

  public static func Get() -> ref<WSSSelectionService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"WSSSelectionService") as WSSSelectionService;
  }

  public func Clear() -> Void {
    this.m_itemKey = "";
    this.m_baseId = "";
    this.m_modelLabel = "";
    this.m_isSupported = false;
    this.m_hasBlockingAttachments = false;
    this.m_isCrafted = false;
    this.m_currentVariantId = "";
  }

  public func CaptureSelection(itemData: InventoryItemData) -> Void {
    let itemId = InventoryItemData.GetID(itemData);
    let itemKey: String;
    let variants: array<ref<WSSVariantOption>>;

    if !ItemID.IsValid(itemId) {
      this.Clear();
      return;
    }

    itemKey = ToString(ItemID.GetCombinedHash(itemId));
    if StrLen(itemKey) > 0 && StrCmp(this.m_itemKey, itemKey) == 0 {
      return;
    }

    this.m_itemKey = itemKey;
    this.m_baseId = TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId));
    this.m_modelLabel = WSSInventoryVariants.GetModelLabel(this.m_baseId);
    variants = WSSInventoryVariants.GetVariants(this.m_baseId);
    this.m_isSupported = ArraySize(variants) > 0;
    this.m_isCrafted = WSSInventoryVariants.IsCraftableBaseID(this.m_baseId);
    this.m_currentVariantId = WSSInventoryVariants.GetCurrentVariantID(this.m_baseId);
    this.m_hasBlockingAttachments = this.m_isSupported && WSSAttachmentInspector.HasInstalledBlockingAttachments(this.m_baseId, itemData);
  }

  public func HasSelection() -> Bool {
    return StrLen(this.m_itemKey) > 0;
  }

  public func IsSupported() -> Bool {
    return this.m_isSupported;
  }

  public func GetItemKey() -> String {
    return this.m_itemKey;
  }

  public func GetBaseId() -> String {
    return this.m_baseId;
  }

  public func GetModelLabel() -> String {
    return this.m_modelLabel;
  }

  public func HasBlockingAttachments() -> Bool {
    return this.m_hasBlockingAttachments;
  }

  public func IsCrafted() -> Bool {
    return this.m_isCrafted;
  }

  public func GetCurrentVariantId() -> String {
    return this.m_currentVariantId;
  }
}

class WSSBridgeStateService extends ScriptableService {
  private let m_bridgeActive: Bool;

  public static func Get() -> ref<WSSBridgeStateService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"WSSBridgeStateService") as WSSBridgeStateService;
  }

  public func SetBridgeActive(active: Bool) -> Void {
    this.m_bridgeActive = active;
  }

  public func IsBridgeActive() -> Bool {
    return this.m_bridgeActive;
  }
}

class WSSFileSystemService extends ScriptableService {
  private let m_storage: ref<FileSystemStorage>;

  public static func Get() -> ref<WSSFileSystemService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"WSSFileSystemService") as WSSFileSystemService;
  }

  private func OnLoad() {
    this.m_storage = FileSystem.GetSharedStorage();
  }

  public func GetStorage() -> ref<FileSystemStorage> {
    if !IsDefined(this.m_storage) {
      this.m_storage = FileSystem.GetSharedStorage();
    }

    return this.m_storage;
  }
}

abstract class WSSCommandBridge {
  public static func QueueSwap(itemKey: String, baseId: String, variantId: String) -> Bool {
    let service = WSSFileSystemService.Get();
    let storage: ref<FileSystemStorage>;
    let file: ref<File>;
    let payload = "swap|" + itemKey + "|" + baseId + "|" + variantId;

    if !IsDefined(service) {
      return false;
    }

    storage = service.GetStorage();
    if !IsDefined(storage) {
      return false;
    }

    file = storage.GetFile("WeaponSkinSwapper.command.txt");
    if !IsDefined(file) {
      return false;
    }

    return file.WriteText(payload, FileSystemWriteMode.Truncate);
  }
}

class WSSInventoryPopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_footer: ref<InMenuPopupFooter>;
  private let m_variantButtons: array<ref<SimpleButton>>;
  private let m_variantIDs: array<String>;
  private let m_statusText: ref<inkText>;
  private let m_commandQueued: Bool;

  protected cb func OnCreate() {
    let bridgeState = WSSBridgeStateService.Get();

    super.OnCreate();
    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);
    }
    this.BuildContent();
    this.BuildFooter();
  }

  protected cb func OnUninitialize() -> Bool {
    let bridgeState = WSSBridgeStateService.Get();

    if !this.m_commandQueued && IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }
  }

  private func BuildContent() -> Void {
    let selection = WSSSelectionService.Get();
    let content = InMenuPopupContent.Create();
    let container: wref<inkCompoundWidget>;
    let selectionText: ref<inkText>;
    let hintText: ref<inkText>;
    let craftedWarningText: ref<inkText>;
    let buttonList: ref<inkVerticalPanel>;

    content.SetTitle(WSSLocalization.Text("popup.title"));
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();

    selectionText = new inkText();
    selectionText.SetName(n"WSSSelectionText");
    selectionText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    selectionText.SetFontStyle(n"Medium");
    selectionText.SetFontSize(28);
    selectionText.SetFitToContent(true);
    selectionText.SetMargin(inkMargin(0.0, 0.0, 0.0, 14.0));
    selectionText.SetText(this.GetSelectionDescription(selection));
    selectionText.Reparent(container);

    hintText = new inkText();
    hintText.SetName(n"WSSHintText");
    hintText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    hintText.SetFontStyle(n"Regular");
    hintText.SetFontSize(22);
    hintText.SetFitToContent(true);
    hintText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    hintText.SetText(this.GetHintText(selection));
    hintText.Reparent(container);

    if IsDefined(selection) && selection.IsCrafted() {
      craftedWarningText = new inkText();
      craftedWarningText.SetName(n"WSSCraftedWarningText");
      craftedWarningText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
      craftedWarningText.SetFontStyle(n"Medium");
      craftedWarningText.SetFontSize(26);
      craftedWarningText.SetFitToContent(true);
      craftedWarningText.SetMargin(inkMargin(0.0, 0.0, 0.0, 20.0));
      craftedWarningText.SetText(WSSLocalization.Text("popup.crafted_warning"));
      craftedWarningText.SetTintColor(new HDRColor(1.0, 0.84, 0.0, 1.0));
      craftedWarningText.Reparent(container);
    }

    this.m_statusText = new inkText();
    this.m_statusText.SetName(n"WSSStatusText");
    this.m_statusText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_statusText.SetFontStyle(n"Regular");
    this.m_statusText.SetFontSize(20);
    this.m_statusText.SetFitToContent(true);
    this.m_statusText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    this.m_statusText.SetText("");
    this.m_statusText.Reparent(container);

    buttonList = new inkVerticalPanel();
    buttonList.SetName(n"WSSButtonList");
    buttonList.SetFitToContent(true);
    buttonList.SetChildMargin(inkMargin(0.0, 10.0, 0.0, 0.0));
    buttonList.Reparent(container);

    this.BuildVariantButtons(buttonList, selection);
  }

  private func BuildVariantButtons(buttonList: ref<inkVerticalPanel>, selection: ref<WSSSelectionService>) -> Void {
    let variants: array<ref<WSSVariantOption>>;
    let emptyText: ref<inkText>;
    let i = 0;

    if !IsDefined(selection) || !selection.HasSelection() {
      emptyText = this.CreateInfoText(WSSLocalization.Text("popup.empty_select_weapon"));
      emptyText.Reparent(buttonList);
      return;
    }

    if !selection.IsSupported() {
      emptyText = this.CreateInfoText(WSSLocalization.Text("popup.empty_no_family"));
      emptyText.Reparent(buttonList);
      return;
    }

    variants = WSSInventoryVariants.GetVariants(selection.GetBaseId());
    if ArraySize(variants) == 0 {
      emptyText = this.CreateInfoText(WSSLocalization.Text("popup.empty_no_targets"));
      emptyText.Reparent(buttonList);
      return;
    }

    while i < ArraySize(variants) {
      let button = SimpleButton.Create();
      let label = WSSLocalization.VariantLabel(variants[i].label);
      if StrCmp(variants[i].id, selection.GetCurrentVariantId()) == 0 {
        label = label + WSSUILabels.CurrentVariantSuffix(selection.IsCrafted());
      }

      button.SetText(label);
      button.SetWidth(860.0);
      button.RegisterToCallback(n"OnBtnClick", this, n"OnVariantButtonClick");
      button.Reparent(buttonList, this.GetGameController());

      ArrayPush(this.m_variantButtons, button);
      ArrayPush(this.m_variantIDs, variants[i].id);
      i += 1;
    }
  }

  private func BuildFooter() -> Void {
    let footer = InMenuPopupFooter.Create();
    let cancel = PopupButton.Create();

    footer.Reparent(this);
    this.m_footer = footer;

    cancel.SetText(WSSLocalization.Text("button.close"));
    cancel.SetInputAction(n"cancel");
    cancel.RegisterToCallback(n"OnBtnClick", this, n"OnCloseButtonClick");
    cancel.Reparent(footer);
  }

  private func GetSelectionDescription(selection: ref<WSSSelectionService>) -> String {
    let description: String;

    if !IsDefined(selection) || !selection.HasSelection() {
      return WSSLocalization.Text("popup.selection_none");
    }

    description = WSSLocalization.Text2("popup.selection", "model", selection.GetModelLabel(), "baseId", selection.GetBaseId());
    if selection.IsCrafted() {
      description += WSSLocalization.Text("popup.selection_crafted_suffix");
    }

    return description;
  }

  private func GetHintText(selection: ref<WSSSelectionService>) -> String {
    return WSSLocalization.Text("popup.hint");
  }

  private func CreateInfoText(text: String) -> ref<inkText> {
    let widget = new inkText();
    widget.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    widget.SetFontStyle(n"Regular");
    widget.SetFontSize(24);
    widget.SetFitToContent(true);
    widget.SetText(text);
    return widget;
  }

  private func SetStatusText(text: String) -> Void {
    if IsDefined(this.m_statusText) {
      this.m_statusText.SetText(text);
    }
  }

  private func IsWidgetWithinButton(widget: wref<inkWidget>, button: ref<SimpleButton>) -> Bool {
    let current = widget;
    let root: wref<inkWidget>;

    if !IsDefined(button) {
      return false;
    }

    root = button.GetRootWidget();
    while IsDefined(current) {
      if Equals(current, root) {
        return true;
      }

      current = current.GetParentWidget();
    }

    return false;
  }

  protected cb func OnVariantButtonClick(widget: wref<inkWidget>) {
    let selection = WSSSelectionService.Get();
    let bridgeState = WSSBridgeStateService.Get();
    let i = 0;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(WSSLocalization.Text("popup.empty_select_weapon"));
      if IsDefined(bridgeState) {
        bridgeState.SetBridgeActive(false);
      }
      this.Close();
      return;
    }

    while i < ArraySize(this.m_variantButtons) {
      if this.IsWidgetWithinButton(widget, this.m_variantButtons[i]) {
        if WSSCommandBridge.QueueSwap(selection.GetItemKey(), selection.GetBaseId(), this.m_variantIDs[i]) {
          this.m_commandQueued = true;
          this.Close();
        } else {
          this.SetStatusText(WSSLocalization.Text("popup.status_send_failed"));
        }
        return;
      }
      i += 1;
    }
  }

  protected cb func OnCloseButtonClick(widget: wref<inkWidget>) {
    let bridgeState = WSSBridgeStateService.Get();

    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }

    this.Close();
  }
}

class WSSMessagePopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_footer: ref<InMenuPopupFooter>;
  private let m_message: String;

  public func SetMessage(message: String) -> Void {
    this.m_message = message;
  }

  protected cb func OnCreate() {
    let content: ref<InMenuPopupContent>;
    let footer: ref<InMenuPopupFooter>;
    let closeButton: ref<PopupButton>;
    let messageText: ref<inkText>;
    let container: wref<inkCompoundWidget>;

    super.OnCreate();

    content = InMenuPopupContent.Create();
    content.SetTitle(WSSLocalization.Text("popup.title"));
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();

    messageText = new inkText();
    messageText.SetName(n"WSSMessageText");
    messageText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    messageText.SetFontStyle(n"Medium");
    messageText.SetFontSize(32);
    messageText.SetFitToContent(true);
    messageText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    messageText.SetText(this.m_message);
    messageText.Reparent(container);

    footer = InMenuPopupFooter.Create();
    footer.Reparent(this);
    this.m_footer = footer;

    closeButton = PopupButton.Create();
    closeButton.SetText(WSSLocalization.Text("button.close"));
    closeButton.SetInputAction(n"cancel");
    closeButton.Reparent(footer);
  }
}

@addField(gameuiInventoryGameController)
private let wssSkinButton: ref<SimpleButton>;

@addField(gameuiInventoryGameController)
private let wssSkinButtonHolder: wref<inkCanvas>;

@addMethod(gameuiInventoryGameController)
public final func WSSEnsureSkinButton() -> Void {
  let root: wref<inkCompoundWidget>;
  let holder: ref<inkCanvas>;
  let button: ref<SimpleButton>;

  if IsDefined(this.wssSkinButton) {
    return;
  }

  root = this.GetRootCompoundWidget();
  if !IsDefined(root) {
    return;
  }

  holder = new inkCanvas();
  holder.SetName(n"WSSSkinButtonHolder");
  holder.SetAnchor(inkEAnchor.TopRight);
  holder.SetAnchorPoint(Vector2(1.0, 0.0));
  holder.SetMargin(inkMargin(0.0, 255.0, 96.0, 0.0));
  holder.SetSize(Vector2(360.0, 100.0));
  holder.SetInteractive(false);
  holder.Reparent(root);

  button = SimpleButton.Create();
  button.SetName(n"WSSSkinButton");
  button.SetText(WSSLocalization.Text("button.weapon_skin"));
  button.SetWidth(320.0);
  button.SetPosition(160.0, 50.0);
  button.RegisterToCallback(n"OnBtnClick", this, n"OnWSSSkinButtonClick");
  button.Reparent(holder, this);

  this.wssSkinButton = button;
  this.wssSkinButtonHolder = holder;
}

@addMethod(gameuiInventoryGameController)
public final func WSSRefreshSkinButtonState() -> Void {
  let service = WSSSelectionService.Get();

  if !IsDefined(this.wssSkinButton) {
    return;
  }

  this.wssSkinButton.SetText(WSSLocalization.Text("button.weapon_skin"));

  if !IsDefined(service) || !service.HasSelection() || !service.IsSupported() {
    this.wssSkinButton.SetDisabled(true);
    return;
  }

  this.wssSkinButton.SetDisabled(false);
}

@addMethod(gameuiInventoryGameController)
protected cb func OnWSSSkinButtonClick(widget: wref<inkWidget>) {
  let selection = WSSSelectionService.Get();
  let popup: ref<WSSInventoryPopup>;
  let messagePopup: ref<WSSMessagePopup>;

  if IsDefined(selection) && selection.HasBlockingAttachments() {
    messagePopup = new WSSMessagePopup();
    messagePopup.SetMessage(WSSLocalization.Text("popup.message_remove_attachments"));
    messagePopup.Open(this);
    return;
  }

  popup = new WSSInventoryPopup();
  popup.Open(this);
}

@addMethod(InventoryItemModeLogicController)
private final func WSSSyncCurrentSelection() -> Void {
  let service = WSSSelectionService.Get();

  if !IsDefined(service) || !IsDefined(this.itemChooser) {
    return;
  }

  service.CaptureSelection(this.itemChooser.GetModifiedItemData());
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();

  this.WSSSyncCurrentSelection();
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.WSSEnsureSkinButton();
    this.m_inventoryController.WSSRefreshSkinButtonState();
  }

  return result;
}

@wrapMethod(InventoryItemModeLogicController)
private final func UpdateAvailableItems() -> Void {
  wrappedMethod();

  this.WSSSyncCurrentSelection();
  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.WSSEnsureSkinButton();
    this.m_inventoryController.WSSRefreshSkinButtonState();
  }
}

@wrapMethod(InventoryItemModeLogicController)
private final func HandleItemClick(const itemData: script_ref<InventoryItemData>, actionName: ref<inkActionName>, opt displayContext: ItemDisplayContext, opt isPlayerLocked: Bool) -> Void {
  let service = WSSSelectionService.Get();

  wrappedMethod(itemData, actionName, displayContext, isPlayerLocked);

  if IsDefined(service) {
    service.CaptureSelection(Deref(itemData));
  }

  if IsDefined(this.m_inventoryController) {
    this.m_inventoryController.WSSRefreshSkinButtonState();
  }
}
