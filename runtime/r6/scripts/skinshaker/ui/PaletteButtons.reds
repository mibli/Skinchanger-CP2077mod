import Codeware.UI.*

// Bounded widget walks; never recurse without a depth and node budget.
public abstract class SSPaletteUI {
  public static func Visible(widget: wref<inkWidget>) -> Bool {
    let depth = 0;
    let parent: wref<inkWidget>;
    while IsDefined(widget) && depth < 64 {
      if !widget.IsVisible() { return false; };
      parent = widget.GetParentWidget();
      if Equals(parent, widget) { return false; };
      widget = parent;
      depth += 1;
    };
    return depth > 0 && !IsDefined(widget);
  }

  public static func Contains(root: wref<inkWidget>, target: wref<inkWidget>) -> Bool {
    if !IsDefined(root) || !IsDefined(target) { return false; };
    let depth = 0;
    while IsDefined(target) && depth < 64 {
      if Equals(target, root) { return true; };
      let parent = target.GetParentWidget();
      if Equals(parent, target) { return false; };
      target = parent;
      depth += 1;
    };
    return false;
  }

  public static func FindTile(widget: wref<inkWidget>, id: ItemID, depth: Int32, out budget: Int32) -> wref<inkCompoundWidget> {
    if !IsDefined(widget) || !ItemID.IsValid(id) || depth >= 32 || budget <= 0 { return null; };
    budget -= 1;
    let container = widget as inkCompoundWidget;
    if !IsDefined(container) { return null; };
    let display = widget.GetController() as InventoryItemDisplayController;
    if !IsDefined(display) { display = widget.GetControllerByType(n"InventoryItemDisplayController") as InventoryItemDisplayController; };
    if IsDefined(display) && display.GetItemID() == id && SSPaletteUI.Visible(widget) { return container; };
    let i = 0;
    let count = container.GetNumChildren();
    let found: wref<inkCompoundWidget>;
    while i < count && i < 512 && budget > 0 {
      found = SSPaletteUI.FindTile(container.GetWidget(i), id, depth + 1, budget);
      if IsDefined(found) { return found; };
      i += 1;
    };
    return null;
  }

  // Layout coordinates relative to the inventory root; the tab itself is
  // outside the item's hit-test ancestry, so it cannot bubble item hover.
  public static func Locate(root: wref<inkCompoundWidget>, tile: wref<inkCompoundWidget>, out position: Vector2, out size: Vector2) -> Bool {
    if !IsDefined(root) || !SSPaletteUI.Visible(tile) { return false; };
    let widget: wref<inkWidget> = tile;
    let parent: wref<inkCompoundWidget>;
    let offset: Vector2;
    let depth = 0;
    position = Vector2(0.0, 0.0);
    size = tile.GetSize();
    while IsDefined(widget) && !Equals(widget, root) && depth < 64 {
      parent = widget.GetParentWidget() as inkCompoundWidget;
      if !IsDefined(parent) || Equals(widget, parent) { return false; };
      offset = parent.GetChildPosition(widget);
      if depth == 0 {
        let measured = parent.GetChildSize(widget);
        if measured.X > 0.0 && measured.Y > 0.0 { size = measured; };
      };
      position.X += offset.X;
      position.Y += offset.Y;
      widget = parent;
      depth += 1;
    };
    if !Equals(widget, root) || size.X <= 0.0 || size.Y <= 0.0 { return false; };
    let bounds = root.GetSize();
    if bounds.X > 0.0 && (position.X + size.X < 0.0 || position.X + size.X > bounds.X) { return false; };
    if bounds.Y > 0.0 && (position.Y + size.Y < 0.0 || position.Y > bounds.Y) { return false; };
    return true;
  }
}

@addMethod(InventoryGenericItemChooser)
public final func SSWeaponTile(id: ItemID) -> wref<inkCompoundWidget> {
  if !ItemID.IsValid(id) { return null; };
  let display = this.GetModifiedItem();
  if IsDefined(display) && display.GetItemID() == id {
    let root = display.GetRootWidget() as inkCompoundWidget;
    if SSPaletteUI.Visible(root) { return root; };
  };
  if IsDefined(this.itemDisplay) && this.itemDisplay.GetItemID() == id && SSPaletteUI.Visible(this.itemDisplay.GetRootWidget()) {
    return this.itemDisplay.GetRootWidget() as inkCompoundWidget;
  };
  return null;
}

public class SSPaletteTab extends SimpleButton {
  public static func Build() -> ref<SSPaletteTab> {
    let tab = new SSPaletteTab();
    tab.CreateInstance();
    tab.SetText("SKIN");
    tab.m_root.SetAnchor(inkEAnchor.TopLeft);
    tab.m_root.SetAnchorPoint(Vector2(0.0, 0.0));
    tab.m_root.SetAffectsLayoutWhenHidden(false);
    tab.m_label.SetFitToContent(false);
    tab.m_label.SetAnchor(inkEAnchor.Centered);
    tab.m_label.SetAnchorPoint(Vector2(0.5, 0.5));
    tab.m_label.SetRenderTransformPivot(Vector2(0.5, 0.5));
    tab.m_label.SetRotation(-90.0);
    tab.m_label.SetFontSize(24);
    tab.m_label.SetInteractive(false);
    tab.m_label.BindProperty(n"tintColor", n"MainColors.Red");
    return tab;
  }

  public func Place(position: Vector2, size: Vector2) -> Void {
    let height = size.Y * 0.68;
    if height < 64.0 { height = 64.0; };
    if height > 150.0 { height = 150.0; };
    this.m_root.SetSize(Vector2(42.0, height));
    this.m_root.SetTranslation(position.X + size.X + 6.0, position.Y + size.Y * 0.73 - height);
    this.m_label.SetSize(Vector2(height, 40.0));
    this.m_label.BindProperty(n"tintColor", n"MainColors.Red");
  }

  // Keep the tab understated: no standard cyan flash or animated solid fill.
  private func ApplyTabColors() -> Void {
    this.m_fill.SetTintColor(ThemeColors.Bittersweet());
    this.m_fill.SetOpacity(this.IsPressed() ? 0.16 : (this.IsHovered() ? 0.08 : 0.0));
    this.m_frame.SetTintColor(this.IsHovered() || this.IsPressed() ? ThemeColors.Bittersweet() : ThemeColors.RedOxide());
    this.m_label.BindProperty(n"tintColor", n"MainColors.Red");
  }

  protected func ApplyHoveredState() { this.ApplyTabColors(); }
  protected func ApplyPressedState() { this.ApplyTabColors(); }
}

@addField(InventoryWeaponItemChooser)
private let ssWeaponPalette: ref<SSPaletteTab>;
@addField(InventoryWeaponItemChooser)
private let ssScopePalette: ref<SSPaletteTab>;
@addField(InventoryWeaponItemChooser)
private let ssPaletteHost: wref<gameuiInventoryGameController>;
@addField(InventoryWeaponItemChooser)
private let ssWeaponID: ItemID;
@addField(InventoryWeaponItemChooser)
private let ssScopeID: ItemID;

@addField(InventoryWeaponItemChooser)
private let ssWeaponTile: wref<inkCompoundWidget>;
@addField(InventoryWeaponItemChooser)
private let ssScopeTile: wref<inkCompoundWidget>;

@addMethod(InventoryWeaponItemChooser)
private final func SSUpdateTab(button: ref<SSPaletteTab>, show: Bool, tile: wref<inkCompoundWidget>, overlay: wref<inkCompoundWidget>, name: CName, callback: CName) -> ref<SSPaletteTab> {
  let position: Vector2;
  let size: Vector2;
  if !show || !IsDefined(overlay) || !SSPaletteUI.Locate(this.ssPaletteHost.GetRootCompoundWidget(), tile, position, size) {
    if IsDefined(button) { button.GetRootWidget().SetVisible(false); };
    return button;
  };
  if !IsDefined(button) || !Equals(button.GetRootWidget().GetParentWidget(), overlay) {
    if IsDefined(button) { button.GetRootWidget().SetVisible(false); };
    button = SSPaletteTab.Build();
    button.SetName(name);
    button.RegisterToCallback(n"OnBtnClick", this, callback);
    button.Reparent(overlay, this.ssPaletteHost);
  };
  button.Place(position, size);
  button.GetRootWidget().SetVisible(true);
  return button;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSRunPalettes(host: wref<gameuiInventoryGameController>, overlay: wref<inkCompoundWidget>, secondary: Bool) -> Void {
  this.ssPaletteHost = host;
  let service = SSPaletteService.Get();
  let data = this.GetModifiedItemData();
  let scope = SSPaletteItems.Scope(data);
  this.ssWeaponID = data.ID;
  this.ssScopeID = scope;
  let weaponTile = this.SSWeaponTile(data.ID);
  let budget = 1024;
  if !IsDefined(weaponTile) { weaponTile = SSPaletteUI.FindTile(this.GetRootWidget(), data.ID, 0, budget); };
  let weaponOptions: array<ref<SSVariantOption>> = SSPaletteItems.WeaponOptions(data.ID);
  let scopeOptions: array<ref<SSVariantOption>> = SSPaletteItems.ScopeOptions(scope);
  let weaponCount = ArraySize(weaponOptions);
  let scopeCount = ArraySize(scopeOptions);
  let scopeTile: wref<inkCompoundWidget>;
  budget = 1024;
  if ItemID.IsValid(scope) { scopeTile = SSPaletteUI.FindTile(this.GetRootWidget(), scope, 0, budget); };
  this.ssWeaponTile = weaponTile;
  this.ssScopeTile = scopeTile;
  let ready = IsDefined(service) && service.IsReady() && service.IsScreenHost(host) && SSPaletteUI.Visible(this.GetRootWidget());
  this.ssWeaponPalette = this.SSUpdateTab(this.ssWeaponPalette, ready && SSPaletteItems.ValidCount(weaponCount, false), weaponTile, overlay, n"SSWeaponPalette", n"OnSSWeaponPalette");
  this.ssScopePalette = this.SSUpdateTab(this.ssScopePalette, ready && SSPaletteItems.ValidCount(scopeCount, true), scopeTile, overlay, n"SSScopePalette", n"OnSSScopePalette");
  let weaponTab = IsDefined(this.ssWeaponPalette) && this.ssWeaponPalette.GetRootWidget().IsVisible();
  let scopeTab = IsDefined(this.ssScopePalette) && this.ssScopePalette.GetRootWidget().IsVisible();
  if IsDefined(service) {
    service.SetDiagnostics(secondary, "Weapon: " + SSRecordNames.Of(ItemID.GetTDBID(data.ID))
      + " | options: " + ToString(weaponCount) + " | tile: " + ToString(IsDefined(weaponTile)) + " | tab: " + ToString(weaponTab)
      + " | scope: " + SSRecordNames.Of(ItemID.GetTDBID(scope)) + " | scope options: " + ToString(scopeCount) + " | scope tile: " + ToString(IsDefined(scopeTile)) + " | scope tab: " + ToString(scopeTab));
  };
}

@addMethod(InventoryWeaponItemChooser)
private final func SSRequestPalette(scopeMode: Bool) -> Bool {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() || !service.IsScreenHost(this.ssPaletteHost) { return false; };
  let tab = scopeMode ? this.ssScopePalette : this.ssWeaponPalette;
  if !IsDefined(tab) || !SSPaletteUI.Visible(tab.GetRootWidget()) { return false; };
  let command = new SSPaletteCommand();
  command.weapon = this.ssWeaponID;
  command.scope = this.ssScopeID;
  command.isScope = scopeMode;
  return service.RequestOpen(this, command);
}

// Directional opening is restricted to the exact visible native tile or
// our sibling tab. No input callbacks are registered on the global host.
@addMethod(InventoryWeaponItemChooser)
public final func SSTargetMode(target: wref<inkWidget>) -> Int32 {
  if !IsDefined(target) {
    let selected = this.GetSelectedItem();
    if IsDefined(selected) { target = selected.GetRootWidget(); };
  };
  if IsDefined(this.ssScopePalette) && SSPaletteUI.Visible(this.ssScopePalette.GetRootWidget())
    && (SSPaletteUI.Contains(this.ssScopeTile, target) || SSPaletteUI.Contains(this.ssScopePalette.GetRootWidget(), target)) { return 2; };
  if IsDefined(this.ssWeaponPalette) && SSPaletteUI.Visible(this.ssWeaponPalette.GetRootWidget())
    && (SSPaletteUI.Contains(this.ssWeaponTile, target) || SSPaletteUI.Contains(this.ssWeaponPalette.GetRootWidget(), target)) { return 1; };
  return 0;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSRequestDirection(mode: Int32) -> Bool {
  if mode == 1 || mode == 2 { return this.SSRequestPalette(mode == 2); };
  return false;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSOpenPalette(command: ref<SSPaletteCommand>) -> Void {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() || !service.IsScreenHost(this.ssPaletteHost) || !IsDefined(command) || !SSPaletteUI.Visible(this.GetRootWidget()) { return; };
  let data = this.GetModifiedItemData();
  if data.ID != command.weapon || !SSPaletteItems.Equipped(data.ID) { return; };
  let options: array<ref<SSVariantOption>>;
  if command.isScope {
    if SSPaletteItems.Scope(data) != command.scope { return; };
    options = SSPaletteItems.ScopeOptions(command.scope);
  } else {
    options = SSPaletteItems.WeaponOptions(command.weapon);
  };
  let count = ArraySize(options);
  if !SSPaletteItems.ValidCount(count, command.isScope) { return; };
  let popup = new SSPalettePopup();
  popup.Setup(command, options);
  service.SetPopup(popup);
  popup.Open(this.ssPaletteHost);
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSWeaponPalette(widget: wref<inkWidget>) {
  this.SSRequestPalette(false);
}

@addMethod(InventoryWeaponItemChooser)
protected cb func OnSSScopePalette(widget: wref<inkWidget>) {
  this.SSRequestPalette(true);
}

// Native callbacks only mark dirty. Widget construction and popup opening
// happen on the existing CET update after the native event has unwound.
@addMethod(InventoryItemModeLogicController)
public final func SSUpdatePalettes() -> Void {
  let service = SSPaletteService.Get();
  if IsDefined(service) { service.RequestUpdate(this); };
}

@addMethod(InventoryItemModeLogicController)
public final func SSRunPaletteUpdate() -> Void {
  if !IsDefined(this.m_inventoryController) { return; };
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.IsScreenHost(this.m_inventoryController) { return; };
  let right = this.itemChooser as InventoryWeaponItemChooser;
  let left = this.m_leftItemChooser as InventoryWeaponItemChooser;
  if Equals(left, right) { left = null; };
  let overlay = service.EnsureOverlay(this.m_inventoryController, right, left);
  if IsDefined(right) { right.SSRunPalettes(this.m_inventoryController, overlay, false); } else { service.SetDiagnostics(false, "No weapon chooser"); };
  if IsDefined(left) { left.SSRunPalettes(this.m_inventoryController, overlay, true); } else { service.SetDiagnostics(true, "No weapon chooser"); };
}

// Use the game's existing input dispatch, once on release. The callback
// only requests a command; the CET tick opens the popup.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnPostOnRelease(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(evt) && !evt.IsHandled() && evt.IsAction(n"navigate_right") && IsDefined(service)
    && service.CanOpen() && service.IsScreenHost(this.m_inventoryController) {
    let right = this.itemChooser as InventoryWeaponItemChooser;
    let left = this.m_leftItemChooser as InventoryWeaponItemChooser;
    let target = evt.GetTarget();
    let rightMode: Int32;
    let leftMode: Int32;
    if IsDefined(right) { rightMode = right.SSTargetMode(target); };
    if IsDefined(left) && !Equals(left, right) { leftMode = left.SSTargetMode(target); };
    if (rightMode > 0 && leftMode == 0 && right.SSRequestDirection(rightMode))
      || (leftMode > 0 && rightMode == 0 && left.SSRequestDirection(leftMode)) {
      evt.Handle();
      return true;
    };
  };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnUninitialize() -> Bool {
  let host = SSSelectionService.Get();
  if IsDefined(host) && Equals(host.GetItemModeController(), this) {
    host.SetItemModeController(null);
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.CancelUI(); };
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
