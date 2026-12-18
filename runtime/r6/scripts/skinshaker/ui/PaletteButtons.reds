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

  // Explicit diagnostics only: inspect the game's live texture references
  // without cloning, mutating or repeatedly traversing the inventory.
  public static func ImageReport(widget: wref<inkWidget>, depth: Int32, out budget: Int32) -> String {
    if !IsDefined(widget) || depth >= 12 || budget <= 0 { return ""; };
    budget -= 1;
    let result: String;
    let image = widget as inkImage;
    if IsDefined(image) {
      let atlas = ResourceAsyncRef.GetHash(image.textureAtlas);
      if atlas != 0ul {
        let size = image.GetSize();
        let tint = image.GetTintColor();
        result = "\n  " + NameToString(image.GetName()) + " | part=" + NameToString(image.GetTexturePart())
          + " | atlas=" + ToString(atlas) + " | " + ToString(size.X) + "x" + ToString(size.Y)
          + " | visible=" + ToString(SSPaletteUI.Visible(image)) + " | opacity=" + ToString(image.GetOpacity())
          + " | tint=" + ToString(tint.Red) + "," + ToString(tint.Green) + "," + ToString(tint.Blue) + "," + ToString(tint.Alpha);
      };
    };
    let parent = widget as inkCompoundWidget;
    if IsDefined(parent) {
      let i = 0;
      let count = parent.GetNumChildren();
      while i < count && i < 128 && budget > 0 {
        result += SSPaletteUI.ImageReport(parent.GetWidget(i), depth + 1, budget);
        i += 1;
      };
    };
    return result;
  }

  public static func TextureReport(tile: wref<inkCompoundWidget>) -> String {
    if !IsDefined(tile) { return "tile unavailable"; };
    let controller = tile.GetController() as InventoryItemDisplayController;
    if !IsDefined(controller) { controller = tile.GetControllerByType(n"InventoryItemDisplayController") as InventoryItemDisplayController; };
    let result: String;
    if IsDefined(controller) { result = controller.SSNativeBackgroundReport(); };
    let budget = 100;
    return result + "\nAll tile images:" + SSPaletteUI.ImageReport(tile, 0, budget);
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

@addMethod(InventoryItemDisplayController)
public final func SSNativeBackgroundReport() -> String {
  let result = "\nEquipped widgets:";
  let budget = 64;
  let widget: inkWidgetRef;
  for widget in this.m_equippedWidgets {
    result += SSPaletteUI.ImageReport(inkWidgetRef.Get(widget), 0, budget);
  };
  result += "\nHighlight widgets:";
  budget = 64;
  for widget in this.m_highlightFrames {
    result += SSPaletteUI.ImageReport(inkWidgetRef.Get(widget), 0, budget);
  };
  return result;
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

public class SSPaletteTab extends CustomButton {
  private let m_frame: ref<inkWidget>;
  private let m_fill: ref<inkWidget>;
  private let m_shapeHeight: Float;
  private let m_appliedLook: Bool;
  private let m_trackingTile: wref<inkCompoundWidget>;
  private let m_sample: Bool;
  private let m_x: Float;
  private let m_y: Float;
  private let m_w: Float;
  private let m_h: Float;
  private let m_stable: Float;
  private let m_alpha: Float;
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
    tab.m_root.SetOpacity(0.0);
    tab.m_root.SetVisible(false);
    tab.m_root.SetInteractive(false);
    return tab;
  }

  protected func CreateWidgets() {
    let root = new inkCanvas();
    root.SetInteractive(true);
    root.SetSize(Vector2(42.0, 64.0));
    let dark = new HDRColor(0.058824, 0.054902, 0.086275, 1.0);
    this.m_frame = SSPaletteShapes.Tab(root, 64.0, false, dark);
    this.m_fill = SSPaletteShapes.Tab(root, 64.0, true, dark);
    this.m_shapeHeight = 64.0;
    let label = new inkText();
    label.SetName(n"label");
    label.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    label.SetFontStyle(n"Medium");
    label.SetLetterCase(textLetterCase.UpperCase);
    label.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    label.SetHorizontalAlignment(textHorizontalAlignment.Center);
    label.SetVerticalAlignment(textVerticalAlignment.Center);
    label.SetInteractive(false);
    label.Reparent(root);
    this.m_root = root;
    this.m_label = label;
    this.SetRootWidget(root);
    this.ApplyTabColors();
  }

  public func Place(position: Vector2, size: Vector2) -> Void {
    let height = size.Y * 0.68;
    if height < 64.0 { height = 64.0; };
    if height > 150.0 { height = 150.0; };
    height = Cast<Float>(Cast<Int32>(height + 0.5));
    if height != this.m_shapeHeight {
      SSPaletteShapes.ResizeTab(this.m_frame, height, false);
      SSPaletteShapes.ResizeTab(this.m_fill, height, true);
      this.m_shapeHeight = height;
    };
    this.m_root.SetSize(Vector2(42.0, height));
    this.m_root.SetTranslation(position.X + size.X + 4.0, position.Y + size.Y * 0.73 - height - 2.0);
    this.m_label.SetSize(Vector2(height, 40.0));
    this.m_label.BindProperty(n"tintColor", n"MainColors.Red");
  }

  // Keep the tab understated: no standard cyan flash or animated solid fill.
  private func ApplyTabColors() -> Void {
    let focused = this.IsHovered() || this.IsPressed();
    let border = this.m_appliedLook
      ? (focused ? new HDRColor(0.286275, 1.0, 1.0, 1.0) : new HDRColor(0.141176, 0.364706, 0.384314, 1.0))
      : (focused ? new HDRColor(0.874510, 0.274510, 0.250980, 1.0) : new HDRColor(0.349020, 0.105882, 0.101961, 1.0));
    let bg = this.m_appliedLook
      ? (focused ? new HDRColor(0.078431, 0.121569, 0.145098, 1.0) : new HDRColor(0.058824, 0.054902, 0.086275, 1.0))
      : (focused ? new HDRColor(0.113725, 0.058824, 0.094118, 1.0) : new HDRColor(0.058824, 0.054902, 0.086275, 1.0));
    this.m_fill.SetTintColor(bg);
    this.m_fill.SetOpacity(1.0);
    this.m_frame.SetTintColor(border);
    this.m_label.BindProperty(n"tintColor", n"MainColors.Red");
  }

  public func SetAppliedLook(applied: Bool) -> Void {
    if !Equals(this.m_appliedLook, applied) {
      this.m_appliedLook = applied;
      this.ApplyTabColors();
    };
  }

  public func SetTile(tile: wref<inkCompoundWidget>) -> Void {
    if !Equals(this.m_trackingTile, tile) {
      this.m_trackingTile = tile;
      this.m_sample = false;
      this.m_stable = 0.0;
      this.m_alpha = 0.0;
      this.m_root.SetInteractive(false);
      this.m_root.SetOpacity(0.0);
      this.m_root.SetVisible(false);
    };
  }

  // Never leave a clickable tab at an old animated position. Wait for
  // consecutive stable real-time layout samples, then reveal in 90 ms.
  // This is a geometric check only; it performs no catalogue lookup.
  public func Track(root: wref<inkCompoundWidget>, dt: Float, allow: Bool) -> Void {
    let pos: Vector2;
    let size: Vector2;
    let valid = allow && SSPaletteUI.Locate(root, this.m_trackingTile, pos, size);
    let unchanged = valid && this.m_sample && AbsF(pos.X - this.m_x) <= 0.5 && AbsF(pos.Y - this.m_y) <= 0.5
      && AbsF(size.X - this.m_w) <= 0.5 && AbsF(size.Y - this.m_h) <= 0.5;
    if valid {
      if !unchanged {
        this.m_x = pos.X;
        this.m_y = pos.Y;
        this.m_w = size.X;
        this.m_h = size.Y;
      };
      this.m_sample = true;
    } else {
      this.m_sample = false;
    };
    if unchanged {
      if this.m_stable < 0.10 { this.m_stable += dt; };
    } else {
      this.m_stable = 0.0;
    };
    if !valid || this.m_stable < 0.09 {
      if this.m_alpha <= 0.0 && !this.m_root.IsVisible() { return; };
      this.m_root.SetInteractive(false);
      this.m_alpha -= dt / 0.06;
      if this.m_alpha <= 0.0 {
        this.m_alpha = 0.0;
        this.m_root.SetVisible(false);
      };
      this.m_root.SetOpacity(this.m_alpha);
      return;
    };
    if this.m_alpha >= 1.0 && this.m_root.IsVisible() { return; };
    // Place from absolute coordinates, not previous tab translation.
    if this.m_alpha <= 0.0 || !this.m_root.IsVisible() {
      this.Place(Vector2(this.m_x, this.m_y), Vector2(this.m_w, this.m_h));
      this.m_root.SetVisible(true);
    };
    this.m_alpha += dt / 0.09;
    if this.m_alpha >= 1.0 {
      this.m_alpha = 1.0;
      this.m_root.SetInteractive(true);
    };
    this.m_root.SetOpacity(this.m_alpha);
  }

  public func LeftEdge() -> Float { return this.m_x + this.m_w + 4.0; }

  public func HasTarget() -> Bool { return IsDefined(this.m_trackingTile); }

  public func IsSettled() -> Bool {
    return this.m_sample && this.m_stable >= 0.09 && this.m_alpha >= 1.0 && SSPaletteUI.Visible(this.m_root);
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
public final func SSTrackPalettes(dt: Float, allow: Bool) -> Void {
  if !IsDefined(this.ssPaletteHost) { return; };
  let root = this.ssPaletteHost.GetRootCompoundWidget();
  if IsDefined(this.ssWeaponPalette) { this.ssWeaponPalette.Track(root, dt, allow); };
  if IsDefined(this.ssScopePalette) { this.ssScopePalette.Track(root, dt, allow); };
}

@addMethod(InventoryWeaponItemChooser)
public final func SSTabStatus() -> String {
  let weapon = IsDefined(this.ssWeaponPalette) && this.ssWeaponPalette.IsSettled();
  let scope = IsDefined(this.ssScopePalette) && this.ssScopePalette.IsSettled();
  return " | settled weapon: " + ToString(weapon) + " | settled scope: " + ToString(scope);
}

@addMethod(InventoryWeaponItemChooser)
public final func SSTextureReport() -> String {
  return "Weapon:\n" + SSPaletteUI.TextureReport(this.ssWeaponTile)
    + "\nScope:\n" + SSPaletteUI.TextureReport(this.ssScopeTile);
}

@addMethod(InventoryWeaponItemChooser)
private final func SSUpdateTab(button: ref<SSPaletteTab>, show: Bool, tile: wref<inkCompoundWidget>, overlay: wref<inkCompoundWidget>, name: CName, callback: CName) -> ref<SSPaletteTab> {
  if !show || !IsDefined(overlay) || !IsDefined(tile) {
    if IsDefined(button) { button.SetTile(null); };
    return button;
  };
  if !IsDefined(button) || !Equals(button.GetRootWidget().GetParentWidget(), overlay) {
    if IsDefined(button) { button.SetTile(null); };
    button = SSPaletteTab.Build();
    button.SetName(name);
    button.RegisterToCallback(n"OnBtnClick", this, callback);
    button.Reparent(overlay, this.ssPaletteHost);
  };
  button.SetTile(tile);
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
  let weapons = SSRuntimeWeaponSystem.Get();
  let scopes = SSRuntimeScopeSystem.Get();
  if IsDefined(this.ssWeaponPalette) { this.ssWeaponPalette.SetAppliedLook(IsDefined(weapons) && ItemID.IsValid(data.ID) && TDBID.IsValid(weapons.Variant(data.ID))); };
  if IsDefined(this.ssScopePalette) { this.ssScopePalette.SetAppliedLook(IsDefined(scopes) && ItemID.IsValid(scope) && TDBID.IsValid(scopes.Variant(scope))); };
  let weaponTab = ready && IsDefined(this.ssWeaponPalette) && IsDefined(weaponTile) && SSPaletteItems.ValidCount(weaponCount, false);
  let scopeTab = ready && IsDefined(this.ssScopePalette) && IsDefined(scopeTile) && SSPaletteItems.ValidCount(scopeCount, true);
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
  if !IsDefined(tab) || !tab.IsSettled() { return false; };
  let command = new SSPaletteCommand();
  command.weapon = this.ssWeaponID;
  command.scope = this.ssScopeID;
  command.isScope = scopeMode;
  return service.RequestOpen(this, command);
}

// Record the identity of the last real item focus, independently of tab
// settling and transient native hover-out / hover-in refreshes.
@addMethod(InventoryWeaponItemChooser)
public final func SSModeForTile(target: wref<inkWidget>) -> Int32 {
  if !IsDefined(target) { return 0; };
  if SSPaletteUI.Contains(this.ssScopeTile, target) { return 2; };
  if SSPaletteUI.Contains(this.ssWeaponTile, target) { return 1; };
  return 0;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSHoveredTabMode() -> Int32 {
  if IsDefined(this.ssScopePalette) && this.ssScopePalette.IsSettled() && this.ssScopePalette.IsHovered() { return 2; };
  if IsDefined(this.ssWeaponPalette) && this.ssWeaponPalette.IsSettled() && this.ssWeaponPalette.IsHovered() { return 1; };
  return 0;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSFocusIdentity(mode: Int32) -> ItemID {
  return mode == 2 ? this.ssScopeID : this.ssWeaponID;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSFocusMatches(mode: Int32, id: ItemID) -> Bool {
  if (mode != 1 && mode != 2) || !ItemID.IsValid(id) || this.SSFocusIdentity(mode) != id { return false; };
  return mode == 2 ? IsDefined(this.ssScopePalette) : IsDefined(this.ssWeaponPalette);
}

@addMethod(InventoryWeaponItemChooser)
public final func SSRequestHotkey(mode: Int32) -> Bool {
  if mode == 1 || mode == 2 { return this.SSRequestPalette(mode == 2); };
  return false;
}

@addMethod(InventoryWeaponItemChooser)
public final func SSRequestReopen(command: ref<SSPaletteCommand>) -> Bool {
  let service = SSPaletteService.Get();
  if !IsDefined(service) || !service.CanOpen() || !service.IsScreenHost(this.ssPaletteHost) || !IsDefined(command) { return false; };
  let tab = command.isScope ? this.ssScopePalette : this.ssWeaponPalette;
  if !IsDefined(tab) || !tab.IsSettled() { return false; };
  let data = this.GetModifiedItemData();
  if data.ID != command.weapon || !SSPaletteItems.Equipped(data.ID) { return false; };
  if command.isScope && SSPaletteItems.Scope(data) != command.scope { return false; };
  return service.RequestOpen(this, command);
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
  let tile = command.isScope ? this.ssScopeTile : this.ssWeaponTile;
  let root = this.ssPaletteHost.GetRootCompoundWidget();
  let position: Vector2;
  let size: Vector2;
  if !SSPaletteUI.Locate(root, tile, position, size) { return; };
  let tab = command.isScope ? this.ssScopePalette : this.ssWeaponPalette;
  if !IsDefined(tab) || !tab.IsSettled() { return; };
  // Capture real draw-space coordinates while the inventory is still visible.
  let tileRect = GetScreenPosition(tile);
  let tabRect = GetScreenPosition(tab.GetRootWidget());
  let screenAnchor = Vector2(tabRect.Left, tileRect.Top);
  let screenTileHeight = tileRect.Bottom - tileRect.Top;
  let screenValid = tileRect.Right > tileRect.Left && screenTileHeight > 0.0 && tabRect.Right > tabRect.Left
    && tabRect.Bottom > tabRect.Top && tabRect.Left > 0.0 && tileRect.Top > 0.0;
  let popup = new SSPalettePopup();
  popup.Setup(command, options, position, size, root.GetSize(), tab.LeftEdge(), screenAnchor, screenTileHeight, screenValid);
  service.SetPopup(popup, this, command);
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

@addMethod(InventoryItemModeLogicController)
public final func SSGetButtonHints() -> wref<ButtonHints> {
  return this.m_buttonHintsController;
}

// Secondary protection: even if a native post callback is dispatched for a
// consumed event, the inventory's own selection logic must not navigate
// under the modal palette.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnPostOnRelease(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) && service.BlockInventoryNavigation(this.m_inventoryController, evt) {
    service.RecordPostGuard();
    evt.Consume();
    evt.Handle();
    return true;
  };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnPostOnAxis(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) && service.BlockInventoryNavigation(this.m_inventoryController, evt) {
    service.RecordPostGuard();
    evt.Consume();
    evt.Handle();
    return true;
  };
  return wrappedMethod(evt);
}

// Observe the game's actual hover events (mouse or virtual menu cursor).
// All callbacks only record context; no native input is consumed.
@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemChooserItemHoverOver(evt: ref<ItemChooserItemHoverOver>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) && IsDefined(evt) && IsDefined(evt.targetItem) {
    service.HoverTile(this.m_inventoryController, evt.targetItem.GetRootWidget());
  };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemChooserItemHoverOut(evt: ref<ItemChooserItemHoverOut>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) { service.HoverTile(this.m_inventoryController, null); };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemDisplayHoverOver(evt: ref<ItemDisplayHoverOverEvent>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) && IsDefined(evt) {
    let target = evt.widget;
    if IsDefined(evt.display) { target = evt.display.GetRootWidget(); };
    service.HoverTile(this.m_inventoryController, target);
  };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnItemDisplayHoverOut(evt: ref<ItemDisplayHoverOutEvent>) -> Bool {
  let service = SSPaletteService.Get();
  if IsDefined(service) { service.HoverTile(this.m_inventoryController, null); };
  return wrappedMethod(evt);
}

@wrapMethod(InventoryItemModeLogicController)
protected cb func OnUninitialize() -> Bool {
  let host = SSSelectionService.Get();
  let controller: wref<InventoryItemModeLogicController> = this;
  if IsDefined(host) && Equals(host.GetItemModeController(), controller) {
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

// Shared literal keycaps: bypass the native action resolver for raw keys.
public abstract class SSPaletteHint {
  public static func Create(parent: wref<inkCompoundWidget>, keyText: String, labelText: String, width: Float) -> ref<inkCanvas> {
    let row = new inkCanvas();
    row.SetName(n"SSKeycapHint");
    row.SetSize(Vector2(width, 58.0));
    row.SetVAlign(inkEVerticalAlign.Center);
    row.SetInteractive(false);
    row.Reparent(parent);
    let single = StrLen(keyText) == 1;
    let keyWidth = single ? 58.0 : Cast<Float>(StrLen(keyText)) * 12.0 + 24.0;
    let keyHeight = single ? 58.0 : 46.0;
    let keyY = (58.0 - keyHeight) * 0.5;
    let shapeName = single ? n"SSKeyV" : (StrLen(keyText) == 3 ? n"SSKeyEsc" : n"SSKeyEnter");
    SSPaletteShapes.Keycap(row, keyY, keyWidth, keyHeight, shapeName, ThemeColors.ElectricBlue(), ThemeColors.BlackPearl());
    let key = new inkText();
    key.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    key.SetFontStyle(n"Medium");
    key.SetFontSize(single ? 40 : 24);
    key.SetText(keyText);
    key.SetSize(Vector2(keyWidth, keyHeight));
    key.SetTranslation(0.0, keyY + 2.0);
    key.SetHorizontalAlignment(textHorizontalAlignment.Center);
    key.SetVerticalAlignment(textVerticalAlignment.Center);
    key.SetTintColor(ThemeColors.ElectricBlue());
    key.SetInteractive(false);
    key.Reparent(row);
    let label = new inkText();
    label.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    label.SetFontStyle(n"Medium");
    label.SetFontSize(48);
    label.SetText(labelText);
    label.SetSize(Vector2(width - keyWidth - 8.0, 58.0));
    label.SetTranslation(keyWidth + 8.0, 0.0);
    label.SetHorizontalAlignment(textHorizontalAlignment.Left);
    label.SetVerticalAlignment(textVerticalAlignment.Center);
    label.SetTintColor(ThemeColors.Bittersweet());
    label.SetInteractive(false);
    label.Reparent(row);
    return row;
  }
}

// Keep a real ButtonHintListItem in the native list. The private marker is
// used only for ownership; the input display accepts the actual raw key.
// This avoids registering a fake action or inserting a foreign canvas into
// a native list whose lookup methods assume ButtonHintListItem controllers.
@addMethod(ButtonHints)
public final func SSFindAppearanceHint() -> wref<inkWidget> {
  let holder = this.SSPickerHintHolder();
  if !IsDefined(holder) { return null; };
  let i = 0;
  while i < holder.GetNumChildren() && i < 64 {
    let widget = holder.GetWidget(i);
    if IsDefined(widget) {
      let item = widget.GetController() as ButtonHintListItem;
      if IsDefined(item) && item.CheckAction(n"SSAppearanceOpen") { return widget; };
    };
    i += 1;
  };
  return null;
}

@addMethod(ButtonHints)
public final func SSSetAppearanceHintKey(widget: wref<inkWidget>, key: EInputKey) -> Bool {
  if !IsDefined(widget) { return false; };
  let item = widget.GetController() as ButtonHintListItem;
  if !IsDefined(item) || !IsDefined(item.m_buttonHint) { return false; };
  let keyData: inkInputKeyData;
  inkInputKeyData.SetInputKey(keyData, key);
  item.m_buttonHint.SetInputKey(keyData);
  return true;
}

@addMethod(ButtonHints)
public final func SSCreateAppearanceHint(key: EInputKey) -> wref<inkWidget> {
  let holder = this.SSPickerHintHolder();
  if !IsDefined(holder) { return null; };
  let row = this.SSFindAppearanceHint();
  if !IsDefined(row) {
    row = this.SpawnFromLocal(holder, n"ButtonHintListItem");
    if !IsDefined(row) { return null; };
    let item = row.GetController() as ButtonHintListItem;
    if !IsDefined(item) {
      holder.RemoveChild(row);
      return null;
    };
    item.m_actionName = n"SSAppearanceOpen";
    inkTextRef.SetText(item.m_label, "Change appearance");
  };
  if !this.SSSetAppearanceHintKey(row, key) {
    holder.RemoveChild(row);
    return null;
  };
  return row;
}

@addMethod(ButtonHints)
public final func SSPickerHintHolder() -> wref<inkCompoundWidget> {
  return inkCompoundRef.Get(this.m_horizontalHolder) as inkCompoundWidget;
}

@addMethod(ButtonHints)
public final func SSCreatePickerHints() -> wref<inkWidget> {
  let holder = this.SSPickerHintHolder();
  if !IsDefined(holder) { return null; };
  let strip = new inkCanvas();
  strip.SetName(n"SSPickerHints");
  strip.SetSize(Vector2(456.0, 58.0));
  strip.SetVAlign(inkEVerticalAlign.Center);
  strip.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
  strip.SetInteractive(false);
  strip.Reparent(holder);
  // Spawn the same native hint library as the inventory. Unlike a raw key,
  // these actions are registered with the game's device-aware input display.
  // Keep the new controller separate from the inventory's ordinary rows.
  let nativeRoot = this.SpawnFromLocal(strip, n"Root");
  if IsDefined(nativeRoot) {
    let native = ButtonHintsEx.Wrap(nativeRoot);
    let nativeController = nativeRoot.GetController() as ButtonHints;
    if IsDefined(native) && IsDefined(nativeController) {
      nativeRoot.SetAnchor(inkEAnchor.Fill);
      nativeRoot.SetInteractive(false);
      nativeRoot.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
      // This native holder displays the last registered hint on the left.
      native.AddButtonHint(n"cancel", "Back");
      native.AddButtonHint(n"proceed", "Apply");
      native.Show();
      let nativeHolder = nativeController.SSPickerHintHolder();
      if IsDefined(nativeHolder) {
        nativeHolder.SetChildMargin(inkMargin(48.0, 0.0, 0.0, 0.0));
        nativeHolder.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
      };
      strip.SetName(n"SSPickerHintsNative");
      return strip;
    };
    strip.RemoveChild(nativeRoot);
  };
  // Fallback when the local native library is unavailable.
  strip.SetName(n"SSPickerHintsFallback");
  let apply = SSPaletteHint.Create(strip, "ENTER", "Apply", 204.0);
  let close = SSPaletteHint.Create(strip, "ESC", "Back", 204.0);
  apply.SetTranslation(0.0, 0.0);
  close.SetTranslation(252.0, 0.0);
  return strip;
}

@addField(gameuiInventoryGameController)
private let ssPaletteGuardRegistered: Bool;

@addMethod(gameuiInventoryGameController)
public final func SSRegisterPaletteGuard() -> Void {
  if this.ssPaletteGuardRegistered { return; };
  this.RegisterToGlobalInputCallback(n"OnPreOnPress", this, n"SSPaletteGuardPress");
  this.RegisterToGlobalInputCallback(n"OnPreOnRelease", this, n"SSPaletteGuardRelease");
  this.RegisterToGlobalInputCallback(n"OnPreOnHold", this, n"SSPaletteGuardOther");
  this.RegisterToGlobalInputCallback(n"OnPreOnRepeat", this, n"SSPaletteGuardOther");
  this.ssPaletteGuardRegistered = true;
}

@addMethod(gameuiInventoryGameController)
protected cb func SSPaletteGuardPress(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  return IsDefined(service) && service.GuardHostInput(this, evt, 1);
}

@addMethod(gameuiInventoryGameController)
protected cb func SSPaletteGuardOther(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  return IsDefined(service) && service.GuardHostInput(this, evt, 3);
}


@addMethod(gameuiInventoryGameController)
protected cb func SSPaletteGuardRelease(evt: ref<inkPointerEvent>) -> Bool {
  let service = SSPaletteService.Get();
  return IsDefined(service) && service.GuardHostInput(this, evt, 2);
}
