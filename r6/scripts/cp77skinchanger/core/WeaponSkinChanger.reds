import Codeware.UI.*
import RedFileSystem.*


// Core-логіка: сервіси, дані про варіанти, перевірка приєднань,
// міст до RedFileSystem, хуки на інвентар. Сама побудова UI-попапу
// (WSSInventoryPopup, WSSMessagePopup, WSSUILabels) винесена в
// окремий файл UI/SkinSwapperMenu.reds — обидва файли компілюються
// в одному глобальному просторі імен redscript, тож перехресні
// посилання між класами працюють без додаткових import.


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


  // варіанти беруться з VariantFamilyResolver.GetFamilyVariantsByTDBID -
  // реального сканування TweakDB за appearanceResourceName + токен родини +
  // тір рідкості (п'ять фільтрів, підтверджено на 8 моделях зброї,
  // деталі в documentation_plan_v3.md, розділ 4, Крок 2).

  public static func GetVariants(baseId: String) -> array<ref<WSSVariantOption>> {
    return WSSInventoryVariants.GetVariantsFor(baseId, false);
  }

  public static func GetIconicVariants(baseId: String) -> array<ref<WSSVariantOption>> {
    return WSSInventoryVariants.GetVariantsFor(baseId, true);
  }

  private static func GetVariantsFor(baseId: String, iconic: Bool) -> array<ref<WSSVariantOption>> {
    let variants: array<ref<WSSVariantOption>>;
    let weaponTDBID: TweakDBID = TDBID.Create(baseId);
    let recordIDs: array<TweakDBID>;
    let i = 0;

    if iconic {
      recordIDs = VariantFamilyResolver.GetIconicFamilyVariantsByTDBID(weaponTDBID);
    } else {
      recordIDs = VariantFamilyResolver.GetFamilyVariantsByTDBID(weaponTDBID);
    }

    while i < ArraySize(recordIDs) {
      let candidateId: String = TDBID.ToStringDEBUG(recordIDs[i]);
      let candidateLabel: String = WSSInventoryVariants.PrettifyVariantSuffix(VariantFamilyResolver.GetVariantDisplayLabel(recordIDs[i]));
      ArrayPush(variants, WSSVariantOption.Create(candidateId, candidateLabel));
      i += 1;
    }

    return variants;
  }

  // Людяна назва родини зброї для заголовку попапу - тепер через
  // VariantFamilyResolver.GetFamilyLabel замість старого GetVariantFamilyID.
  public static func GetModelLabel(baseId: String) -> String {
    let weaponTDBID: TweakDBID = TDBID.Create(baseId);
    return WSSInventoryVariants.PrettifyVariantSuffix(VariantFamilyResolver.GetFamilyLabel(weaponTDBID));
  }

  // Поточний варіант - оскільки GetFamilyVariantsByTDBID завжди включає
  // саму зброю в руках (задокументовано в VariantFamilyResolver), у типовому
  // випадку baseId вже присутній у списку варіантів, і саме він і є "поточним".
  // Виняток — крафтована зброя (Craftable_*), чий власний запис може не
  // потрапити в Preset_-родину; тоді пробуємо "_Default", інакше перший-ліпший.
  private static func FindCurrentVariantID(baseId: String, variants: array<ref<WSSVariantOption>>) -> String {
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

  public static func GetCurrentVariantID(baseId: String) -> String {
    return WSSInventoryVariants.FindCurrentVariantID(baseId, WSSInventoryVariants.GetVariants(baseId));
  }

  public static func GetCurrentIconicVariantID(baseId: String) -> String {
    return WSSInventoryVariants.FindCurrentVariantID(baseId, WSSInventoryVariants.GetIconicVariants(baseId));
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
  private let m_isIconic: Bool;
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
    this.m_isIconic = false;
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
    this.m_isIconic = VariantFamilyResolver.IsIconicWeapon(ItemID.GetTDBID(itemId));
    if this.m_isIconic {
      variants = WSSInventoryVariants.GetIconicVariants(this.m_baseId);
    } else {
      variants = WSSInventoryVariants.GetVariants(this.m_baseId);
    }
    // * Iconic зброя: кнопку завжди показуємо — попап пояснює ситуацію і пропонує розблокування.
    this.m_isSupported = this.m_isIconic || ArraySize(variants) > 0;
    this.m_isCrafted = WSSInventoryVariants.IsCraftableBaseID(this.m_baseId);
    if this.m_isIconic {
      this.m_currentVariantId = WSSInventoryVariants.GetCurrentIconicVariantID(this.m_baseId);
    } else {
      this.m_currentVariantId = WSSInventoryVariants.GetCurrentVariantID(this.m_baseId);
    }
    this.m_hasBlockingAttachments = this.m_isSupported && WSSAttachmentInspector.HasInstalledBlockingAttachments(this.m_baseId, itemData);
  }

  public func HasSelection() -> Bool {
    return StrLen(this.m_itemKey) > 0;
  }

  public func IsSupported() -> Bool {
    return this.m_isSupported;
  }

  public func IsIconic() -> Bool {
    return this.m_isIconic;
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

    file = storage.GetFile("SkinChanger.command.txt");
    if !IsDefined(file) {
      return false;
    }

    return file.WriteText(payload, FileSystemWriteMode.Truncate);
  }
}

// Хуки на нативний інвентар: кнопка "Weapon Skin", синхронізація
// вибору предмета. Створення попапів (WSSInventoryPopup/
// WSSMessagePopup) відбувається тут, але самі класи цих попапів
// тепер визначені в UI/SkinSwapperMenu.reds — виклик `new
// WSSInventoryPopup()` працює без додаткового import, бо це наш
// власний клас у тому самому глобальному просторі redscript.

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
  holder.SetAnchor(inkEAnchor.TopLeft);
  holder.SetAnchorPoint(Vector2(0.0, 0.0));
  holder.SetMargin(inkMargin(56.0, 248.0, 0.0, 0.0));
  holder.SetSize(Vector2(360.0, 100.0));
  holder.SetInteractive(false);
  holder.Reparent(root);

  button = SimpleButton.Create();
  button.SetName(n"WSSSkinButton");
  button.SetText(WSSLocalization.Text("button.weapon_skin"));
  button.SetWidth(320.0);
  button.SetPosition(340.0, 0.0);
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
