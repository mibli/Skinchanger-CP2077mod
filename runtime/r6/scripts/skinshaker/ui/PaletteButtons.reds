import Codeware.UI.*

// One pair of buttons per actual weapon chooser. They follow the tile, not
// screen coordinates or a globally remembered hovered selection.
@addMethod(InventoryGenericItemChooser)
public final func SSWeaponTile() -> wref<inkCompoundWidget> {
  if IsDefined(this.itemDisplay) {
    return this.itemDisplay.GetRootWidget() as inkCompoundWidget;
  };
  return null;
}

@addField(InventoryWeaponItemChooser)
private let ssWeaponPalette: ref<SimpleButton>;

@addField(InventoryWeaponItemChooser)
private let ssScopePalette: ref<SimpleButton>;

@addField(InventoryWeaponItemChooser)
private let ssPaletteHost: wref<gameuiInventoryGameController>;

// Discover the real attachment display within this chooser, by exact ItemID.
// This avoids private, version-dependent scope-container widget references.
@addMethod(InventoryWeaponItemChooser)
private final func SSFindScopeTile(widget: wref<inkWidget>, scope: ItemID) -> wref<inkCompoundWidget> {
  if !IsDefined(widget) || !ItemID.IsValid(scope) { return null; };
  let container = widget as inkCompoundWidget;
  if !IsDefined(container) { return null; };
  let display = widget.GetController() as InventoryItemDisplayController;
  if !IsDefined(display) {
    display = widget.GetControllerByType(n"InventoryItemDisplayController") as InventoryItemDisplayController;
  };
  if IsDefined(display) && display.GetItemID() == scope {
    return container;
  };
  let i: Int32 = 0;
  let found: wref<inkCompoundWidget>;
  while i < container.GetNumChildren() {
    found = this.SSFindScopeTile(container.GetWidget(i), scope);
    if IsDefined(found) { return found; };
    i += 1;
  };
  return null;
}

@addMethod(InventoryWeaponItemChooser)
private final func SSScopeTile(scope: ItemID) -> wref<inkCompoundWidget> {
  return this.SSFindScopeTile(this.GetRootWidget(), scope);
}

@addMethod(InventoryWeaponItemChooser)
private final func SSBuildPalette(name: CName, callback: CName, parent: wref<inkCompoundWidget>) -> ref<SimpleButton> {
  let button = SimpleButton.Create();
  button.SetName(name);
  button.SetText("");
  button.SetWidth(74.0);
  let root = button.GetRootWidget() as inkCompoundWidget;
  root.SetSize(Vector2(74.0, 68.0));
  root.SetAnchor(inkEAnchor.CenterLeft);
  root.SetAnchorPoint(Vector2(1.0, 0.5));
  root.SetTranslation(-10.0, 0.0);
  root.SetAffectsLayoutWhenHidden(false);
  // Three small swatches form a compact, recognisable palette glyph.
  let swatch: ref<inkRectangle>;
  let i: Int32 = 0;
  while i < 3 {
    swatch = new inkRectangle();
    swatch.SetSize(Vector2(13.0, 28.0));
    swatch.SetAnchor(inkEAnchor.Centered);
    swatch.SetAnchorPoint(Vector2(0.5, 0.5));
    swatch.SetTranslation(Cast<Float>(i - 1) * 17.0, 0.0);
    swatch.SetTintColor(i == 0 ? new HDRColor(0.15, 0.85, 0.9, 1.0) : (i == 1 ? new HDRColor(0.96, 0.35, 0.48, 1.0) : new HDRColor(0.95, 0.82, 0.40, 1.0)));
    swatch.SetInteractive(false);
    swatch.Reparent(root);
    i += 1;
  };
  button.RegisterToCallback(n"OnBtnClick", this, callback);
  button.Reparent(parent, this.ssPaletteHost);
  return button;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSUpdatePalettes(host: wref<gameuiInventoryGameController>) -> Void {
  if !IsDefined(host) { return; };
  this.ssPaletteHost = host;
  let service = SSPaletteService.Get();
  let weaponTile = this.SSWeaponTile();
  let data = this.GetModifiedItemData();
  let scope = SSPaletteItems.Scope(data);
  let showWeapon = IsDefined(service) && service.IsReady() && IsDefined(weaponTile) && ArraySize(SSPaletteItems.WeaponOptions(data.ID)) > 0;
  let showScope = IsDefined(service) && service.IsReady() && ArraySize(SSPaletteItems.ScopeOptions(scope)) > 0;
  let scopeTile: wref<inkCompoundWidget>;
  if showScope {
    scopeTile = this.SSScopeTile(scope);
    showScope = IsDefined(scopeTile);
  };
  if showWeapon {
    if !IsDefined(this.ssWeaponPalette) || !Equals(this.ssWeaponPalette.GetRootWidget().GetParentWidget(), weaponTile) {
      if IsDefined(this.ssWeaponPalette) { this.ssWeaponPalette.GetRootWidget().SetVisible(false); };
      this.ssWeaponPalette = this.SSBuildPalette(n"SSWeaponPalette", n"OnSSWeaponPalette", weaponTile);
    };
  };
  if showScope {
    if !IsDefined(this.ssScopePalette) || !Equals(this.ssScopePalette.GetRootWidget().GetParentWidget(), scopeTile) {
      if IsDefined(this.ssScopePalette) { this.ssScopePalette.GetRootWidget().SetVisible(false); };
      this.ssScopePalette = this.SSBuildPalette(n"SSScopePalette", n"OnSSScopePalette", scopeTile);
    };
  };
  if IsDefined(this.ssWeaponPalette) { this.ssWeaponPalette.GetRootWidget().SetVisible(showWeapon); };
  if IsDefined(this.ssScopePalette) { this.ssScopePalette.GetRootWidget().SetVisible(showScope); };
}

@addMethod(InventoryWeaponItemChooser)
private final func SSOpenPalette(scopeMode: Bool) -> Void {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() || !IsDefined(this.ssPaletteHost) { return; };
  let data = this.GetModifiedItemData();
  if !SSPaletteItems.Equipped(data.ID) { return; };
  let command = new SSPaletteCommand();
  command.weapon = data.ID;
  command.isScope = scopeMode;
  let options: array<ref<SSVariantOption>>;
  if scopeMode {
    command.scope = SSPaletteItems.Scope(data);
    options = SSPaletteItems.ScopeOptions(command.scope);
  } else {
    options = SSPaletteItems.WeaponOptions(command.weapon);
  };
  if ArraySize(options) == 0 { return; };
  let popup = new SSPalettePopup();
  popup.Setup(command, options);
  service.SetPopup(popup);
  popup.Open(this.ssPaletteHost);
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSWeaponPalette(widget: wref<inkWidget>) {
  this.SSOpenPalette(false);
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSScopePalette(widget: wref<inkWidget>) {
  this.SSOpenPalette(true);
}

// Sync the actual left/right detail choosers after the game's own UI updates.
@addMethod(InventoryItemModeLogicController)
public final func SSUpdatePalettes() -> Void {
  if !IsDefined(this.m_inventoryController) { return; };
  let right = this.itemChooser as InventoryWeaponItemChooser;
  let left = this.m_leftItemChooser as InventoryWeaponItemChooser;
  if IsDefined(right) { right.SSUpdatePalettes(this.m_inventoryController); };
  if IsDefined(left) && !Equals(left, right) { left.SSUpdatePalettes(this.m_inventoryController); };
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
