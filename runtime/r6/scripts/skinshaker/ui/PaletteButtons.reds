import Codeware.UI.*

// Prefer the live main-item display. The exact-ID search below is also used
// as a fallback; a missing catalogue is distinct from a missing widget.
@addMethod(InventoryGenericItemChooser)
public final func SSWeaponTile(id: ItemID) -> wref<inkCompoundWidget> {
  let display = this.GetModifiedItem();
  if IsDefined(display) && display.GetItemID() == id {
    let root = display.GetRootWidget() as inkCompoundWidget;
    if IsDefined(root) { return root; };
  };
  if IsDefined(this.itemDisplay) && this.itemDisplay.GetItemID() == id {
    return this.itemDisplay.GetRootWidget() as inkCompoundWidget;
  };
  return null;
}

@addField(InventoryWeaponItemChooser)
private let ssWeaponPalette: ref<SSPaletteTab>;

@addField(InventoryWeaponItemChooser)
private let ssScopePalette: ref<SSPaletteTab>;

@addField(InventoryWeaponItemChooser)
private let ssPaletteHost: wref<gameuiInventoryGameController>;

@addField(InventoryWeaponItemChooser)
private let ssOpenLeft: Bool;

@addMethod(InventoryWeaponItemChooser)
private final func SSFindTile(widget: wref<inkWidget>, id: ItemID) -> wref<inkCompoundWidget> {
  if !IsDefined(widget) || !ItemID.IsValid(id) { return null; };
  let container = widget as inkCompoundWidget;
  if !IsDefined(container) { return null; };
  let display = widget.GetController() as InventoryItemDisplayController;
  if !IsDefined(display) {
    display = widget.GetControllerByType(n"InventoryItemDisplayController") as InventoryItemDisplayController;
  };
  if IsDefined(display) && display.GetItemID() == id { return container; };
  let i: Int32 = 0;
  let found: wref<inkCompoundWidget>;
  while i < container.GetNumChildren() {
    found = this.SSFindTile(container.GetWidget(i), id);
    if IsDefined(found) { return found; };
    i += 1;
  };
  return null;
}

@addMethod(InventoryWeaponItemChooser)
private final func SSBuildTab(name: CName, callback: CName, parent: wref<inkCompoundWidget>) -> ref<SSPaletteTab> {
  let button = SSPaletteTab.Build(parent);
  button.SetName(name);
  button.RegisterToCallback(n"OnBtnClick", this, callback);
  button.Reparent(parent, this.ssPaletteHost);
  return button;
}

@addMethod(InventoryWeaponItemChooser)
private final func SSUpdateTab(button: ref<SSPaletteTab>, show: Bool, tile: wref<inkCompoundWidget>, name: CName, callback: CName) -> ref<SSPaletteTab> {
  if !show || !IsDefined(tile) {
    if IsDefined(button) { SSPaletteUI.Remove(button.GetRootWidget()); };
    return null;
  };
  if !IsDefined(button) || !IsDefined(button.GetRootWidget()) || !Equals(button.GetRootWidget().GetParentWidget(), tile) {
    if IsDefined(button) { SSPaletteUI.Remove(button.GetRootWidget()); };
    return this.SSBuildTab(name, callback, tile);
  };
  button.Resize(tile);
  button.GetRootWidget().SetVisible(true);
  return button;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSUpdatePalettes(host: wref<gameuiInventoryGameController>, openLeft: Bool, secondary: Bool) -> Void {
  if !IsDefined(host) { return; };
  this.ssPaletteHost = host;
  this.ssOpenLeft = openLeft;
  let service = SSPaletteService.Get();
  let data = this.GetModifiedItemData();
  let scope = SSPaletteItems.Scope(data);
  let weaponTile = this.SSWeaponTile(data.ID);
  if !IsDefined(weaponTile) { weaponTile = this.SSFindTile(this.GetRootWidget(), data.ID); };
  let weaponCount = ArraySize(SSPaletteItems.WeaponOptions(data.ID));
  let scopeCount = ArraySize(SSPaletteItems.ScopeOptions(scope));
  let scopeTile: wref<inkCompoundWidget>;
  if scopeCount > 0 { scopeTile = this.SSFindTile(this.GetRootWidget(), scope); };
  let ready = IsDefined(service) && service.IsReady();
  this.ssWeaponPalette = this.SSUpdateTab(this.ssWeaponPalette, ready && weaponCount > 0, weaponTile, n"SSWeaponPalette", n"OnSSWeaponPalette");
  this.ssScopePalette = this.SSUpdateTab(this.ssScopePalette, ready && scopeCount > 0, scopeTile, n"SSScopePalette", n"OnSSScopePalette");
  if IsDefined(service) {
    service.SetDiagnostics(secondary, "Weapon: " + SSRecordNames.Of(ItemID.GetTDBID(data.ID))
      + " | options: " + ToString(weaponCount) + " | tile: " + ToString(IsDefined(weaponTile))
      + " | scope options: " + ToString(scopeCount) + " | scope tile: " + ToString(IsDefined(scopeTile)));
  };
}

@addMethod(InventoryWeaponItemChooser)
private final func SSTabParent(tab: ref<SSPaletteTab>) -> wref<inkCompoundWidget> {
  if !IsDefined(tab) || !SSPaletteUI.Visible(tab.GetRootWidget()) { return null; };
  return tab.GetRootWidget().GetParentWidget() as inkCompoundWidget;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSCurrentPaletteTile(scopeMode: Bool) -> wref<inkCompoundWidget> {
  if scopeMode { return this.SSTabParent(this.ssScopePalette); };
  return this.SSTabParent(this.ssWeaponPalette);
}

@addMethod(InventoryWeaponItemChooser)
public final func SSTargetTabMode(target: wref<inkWidget>) -> Int32 {
  if IsDefined(this.SSTabParent(this.ssScopePalette)) && SSPaletteUI.Contains(this.ssScopePalette.GetRootWidget(), target) { return 2; };
  if IsDefined(this.SSTabParent(this.ssWeaponPalette)) && SSPaletteUI.Contains(this.ssWeaponPalette.GetRootWidget(), target) { return 1; };
  return 0;
}

// Target a slot using the actual event widget. If a direction event has no
// target (e.g. pad navigation), use the native selected display, not a model.
@addMethod(InventoryWeaponItemChooser)
public final func SSTargetMode(target: wref<inkWidget>) -> Int32 {
  let weaponTile = this.SSTabParent(this.ssWeaponPalette);
  let scopeTile = this.SSTabParent(this.ssScopePalette);
  let candidate = target;
  if !IsDefined(candidate) {
    let display = this.GetSelectedItem();
    if IsDefined(display) { candidate = display.GetRootWidget(); };
  };
  if SSPaletteUI.Contains(scopeTile, candidate) { return 2; };
  if SSPaletteUI.Contains(weaponTile, candidate) { return 1; };
  return 0;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSOpenPalette(scopeMode: Bool) -> Bool {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() || !IsDefined(this.ssPaletteHost) { return false; };
  let data = this.GetModifiedItemData();
  if !SSPaletteItems.Equipped(data.ID) { return false; };
  let command = new SSPaletteCommand();
  command.weapon = data.ID;
  command.isScope = scopeMode;
  let tile: wref<inkCompoundWidget>;
  let options: array<ref<SSVariantOption>>;
  if scopeMode {
    command.scope = SSPaletteItems.Scope(data);
    options = SSPaletteItems.ScopeOptions(command.scope);
    tile = this.SSTabParent(this.ssScopePalette);
    if !Equals(tile, this.SSFindTile(this.GetRootWidget(), command.scope)) { return false; };
  } else {
    options = SSPaletteItems.WeaponOptions(command.weapon);
    tile = this.SSTabParent(this.ssWeaponPalette);
    let actual = this.SSWeaponTile(command.weapon);
    if !IsDefined(actual) { actual = this.SSFindTile(this.GetRootWidget(), command.weapon); };
    if !Equals(tile, actual) { return false; };
  };
  if !IsDefined(tile) || ArraySize(options) == 0 { return false; };
  let popup = new SSPalettePopup();
  popup.Setup(this, command, options);
  service.SetPopup(popup);
  if !popup.Open(this.ssPaletteHost, tile, this.ssOpenLeft) {
    popup.Close();
    return false;
  };
  return true;
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSWeaponPalette(widget: wref<inkWidget>) {
  this.SSOpenPalette(false);
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSScopePalette(widget: wref<inkWidget>) {
  this.SSOpenPalette(true);
}

@addField(InventoryItemModeLogicController)
private let ssPaletteInputHost: wref<gameuiInventoryGameController>;

@addField(InventoryItemModeLogicController)
private let ssIgnoreRightRelease: Bool;

@addMethod(InventoryItemModeLogicController)
private final func SSUnregisterPaletteInput() -> Void {
  if IsDefined(this.ssPaletteInputHost) {
    this.ssPaletteInputHost.UnregisterFromGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPalettePress");
    this.ssPaletteInputHost.UnregisterFromGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPaletteRelease");
    this.ssPaletteInputHost = null;
  };
  this.ssIgnoreRightRelease = false;
}

@addMethod(InventoryItemModeLogicController)
private final func SSRegisterPaletteInput() -> Void {
  if Equals(this.ssPaletteInputHost, this.m_inventoryController) { return; };
  this.SSUnregisterPaletteInput();
  this.ssPaletteInputHost = this.m_inventoryController;
  this.ssPaletteInputHost.RegisterToGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPalettePress");
  this.ssPaletteInputHost.RegisterToGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPaletteRelease");
}

@addMethod(InventoryItemModeLogicController)
private final func SSTryOpenPalette(evt: ref<inkPointerEvent>, tabOnly: Bool) -> Bool {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() { return false; };
  let right = this.itemChooser as InventoryWeaponItemChooser;
  let left = this.m_leftItemChooser as InventoryWeaponItemChooser;
  let target = evt.GetTarget();
  let rightMode: Int32;
  let leftMode: Int32;
  if IsDefined(right) { rightMode = tabOnly ? right.SSTargetTabMode(target) : right.SSTargetMode(target); };
  if IsDefined(left) && !Equals(left, right) { leftMode = tabOnly ? left.SSTargetTabMode(target) : left.SSTargetMode(target); };
  // Ambiguous direction events must remain vanilla.
  if rightMode > 0 && leftMode == 0 { return right.SSOpenPalette(rightMode == 2); };
  if leftMode > 0 && rightMode == 0 { return left.SSOpenPalette(leftMode == 2); };
  return false;
}

@addMethod(InventoryItemModeLogicController)
private final func SSActivePaletteHost() -> Bool {
  let service = SSSelectionService.Get();
  return IsDefined(service) && Equals(service.GetItemModeController(), this);
}

@addMethod(InventoryItemModeLogicController)
protected cb func OnSSPalettePress(evt: ref<inkPointerEvent>) -> Bool {
  if evt.IsHandled() || !this.SSActivePaletteHost() { return false; };
  let service = SSPaletteService.Get();
  if !IsDefined(service) { return false; };
  let popup = service.GetPopup();
  if IsDefined(popup) {
    if popup.MatchesOwner() && popup.OwnsAction(evt) { evt.Handle(); return true; };
    return false;
  };
  if evt.IsAction(n"navigate_right") && this.SSTryOpenPalette(evt, false) {
    this.ssIgnoreRightRelease = true;
    evt.Handle();
    return true;
  };
  return false;
}

@addMethod(InventoryItemModeLogicController)
protected cb func OnSSPaletteRelease(evt: ref<inkPointerEvent>) -> Bool {
  if this.ssIgnoreRightRelease && evt.IsAction(n"navigate_right") {
    this.ssIgnoreRightRelease = false;
    evt.Handle();
    return true;
  };
  if evt.IsHandled() || !this.SSActivePaletteHost() { return false; };
  let service = SSPaletteService.Get();
  if !IsDefined(service) { return false; };
  let popup = service.GetPopup();
  if IsDefined(popup) {
    if !popup.MatchesOwner() { popup.Close(); return false; };
    if popup.HandleInput(evt) { evt.Handle(); return true; };
    if evt.IsAction(n"click") || evt.IsAction(n"mouse_left") {
      let target = evt.GetTarget();
      if IsDefined(target) && !popup.OwnsTarget(target) { popup.Close(); };
      return false;
    };
    if evt.IsAction(n"prior_menu") || evt.IsAction(n"next_menu") {
      popup.Close();
      return false;
    };
    return false;
  };
  // Confirm on the SKIN tab itself, never hijack the vanilla item confirm.
  if !evt.IsAction(n"mouse_left") && !evt.IsAction(n"click") && (evt.IsAction(n"select") || evt.IsAction(n"proceed"))
    && this.SSTryOpenPalette(evt, true) {
    evt.Handle();
    return true;
  };
  if evt.IsAction(n"navigate_right") && this.SSTryOpenPalette(evt, false) {
    evt.Handle();
    return true;
  };
  return false;
}

// Sync the actual left/right detail choosers after the game's own UI updates.
@addMethod(InventoryItemModeLogicController)
public final func SSUpdatePalettes() -> Void {
  if !IsDefined(this.m_inventoryController) { return; };
  this.SSRegisterPaletteInput();
  let right = this.itemChooser as InventoryWeaponItemChooser;
  let left = this.m_leftItemChooser as InventoryWeaponItemChooser;
  let dual = IsDefined(left) && !Equals(left, right) && SSPaletteUI.Visible(left.GetRootWidget());
  if IsDefined(right) { right.SSUpdatePalettes(this.m_inventoryController, dual, false); };
  if IsDefined(left) && !Equals(left, right) { left.SSUpdatePalettes(this.m_inventoryController, false, true); };
  let service = SSPaletteService.Get();
  if IsDefined(service) { service.ValidatePopup(); };
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnUninitialize() -> Bool {
  this.SSUnregisterPaletteInput();
  let host = SSSelectionService.Get();
  if IsDefined(host) && Equals(host.GetItemModeController(), this) {
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.ClosePopup(); };
  };
  return wrappedMethod();
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemChooserItemChanged(e: ref<ItemChooserItemChanged>) -> Bool {
  let result = wrappedMethod(e);
  this.SSUpdatePalettes();
  return result;
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnDelayedItemEquipped(evt: ref<DelayedItemEquipped>) -> Bool {
  let result = wrappedMethod(evt);
  this.SSUpdatePalettes();
  return result;
}

@wrapMethod(InventoryItemModeLogicController)
private final func RefreshAvailableItems(opt keepCurrentFilter: Bool) -> Void {
  wrappedMethod(keepCurrentFilter);
  this.SSUpdatePalettes();
}

// Rebuild only the affected detail column after the runtime acknowledges a
// successful selection. No equipment events, filter resets or full UI rebuild.
@addMethod(InventoryItemModeLogicController)
public final func SSRefreshPaletteItem(command: ref<SSPaletteCommand>) -> Void {
  if !IsDefined(command) || !IsDefined(this.m_InventoryManager) { return; };
  let right = this.itemChooser;
  let left = this.m_leftItemChooser;
  let refreshRight = IsDefined(right) && right.GetModifiedItemID() == command.weapon;
  let refreshLeft = IsDefined(left) && left.GetModifiedItemID() == command.weapon;
  if !refreshRight && !refreshLeft { return; };
  this.m_InventoryManager.RemoveInventoryItemFromCache(command.weapon);
  if command.isScope { this.m_InventoryManager.RemoveInventoryItemFromCache(command.scope); };
  if refreshRight { right.RefreshItems(); };
  if refreshLeft && !Equals(left, right) { left.RefreshItems(); };
  this.SSUpdatePalettes();
}

// Real attachment changes are allowed to refresh the button state; the picker
// itself never emits this gameplay signal.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemModUpdatedEquiped(value: Variant) -> Bool {
  let result = wrappedMethod(value);
  this.SSUpdatePalettes();
  return result;
}
