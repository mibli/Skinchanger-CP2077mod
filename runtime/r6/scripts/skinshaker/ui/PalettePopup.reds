import Codeware.UI.*

// Lightweight native picker. The renderer and the inventory icon resolver
// remain independent; these images are only the selectable finish thumbnails.
public abstract class SSPaletteThumb {
  public static func Apply(id: TweakDBID, image: ref<inkImage>) -> Bool {
    let rec = TweakDBInterface.GetItemRecord(id);
    if !IsDefined(rec) { return false; };
    let path = TweakDBInterface.GetString(id + t".iconPath", "");
    if StrLen(path) == 0 {
      path = UIInventoryItemsManager.ResolveItemIconName(id, rec, GetPlayer(GetGameInstance()));
    };
    if StrLen(path) == 0 { return false; };
    let icon = TweakDBInterface.GetUIIconRecord(TDBID.Create(path));
    if !IsDefined(icon) && !StrBeginsWith(path, "UIIcon.") {
      icon = TweakDBInterface.GetUIIconRecord(TDBID.Create("UIIcon." + path));
    };
    if !IsDefined(icon) || !ResRef.IsValid(icon.AtlasResourcePath()) || Equals(icon.AtlasPartName(), n"") { return false; };
    image.SetAtlasResource(icon.AtlasResourcePath());
    image.SetTexturePart(icon.AtlasPartName());
    return true;
  }
}

// UI-only helpers. A target must belong to the actual live widget tree.
public abstract class SSPaletteUI {
  public static func Contains(root: wref<inkWidget>, target: wref<inkWidget>) -> Bool {
    if !IsDefined(root) { return false; };
    while IsDefined(target) {
      if Equals(root, target) { return true; };
      target = target.GetParentWidget();
    };
    return false;
  }

  public static func Visible(widget: wref<inkWidget>) -> Bool {
    if !IsDefined(widget) || !inkWidgetHelper.InWindowTree(widget) { return false; };
    while IsDefined(widget) {
      if !widget.IsVisible() { return false; };
      widget = widget.GetParentWidget();
    };
    return true;
  }

  public static func Limit(value: Float, low: Float, high: Float) -> Float {
    if value < low { return low; };
    if value > high { return high; };
    return value;
  }

  public static func Remove(widget: wref<inkWidget>) -> Void {
    if !IsDefined(widget) { return; };
    widget.SetVisible(false);
    let parent = widget.GetParentWidget() as inkCompoundWidget;
    if IsDefined(parent) { parent.RemoveChild(widget); };
  }
}

// Clicks on a contextual control must not also select its parent inventory item.
public class SSPaletteInputButton extends SimpleButton {
  public static func Small(label: String, width: Float) -> ref<SSPaletteInputButton> {
    let button = new SSPaletteInputButton();
    button.CreateInstance();
    button.SetText(label);
    button.m_root.SetSize(Vector2(width, 44.0));
    button.m_label.SetFontSize(24);
    return button;
  }

  protected cb func OnPress(evt: ref<inkPointerEvent>) -> Bool {
    if evt.IsAction(n"click") {
      super.OnPress(evt);
      evt.Handle();
      return true;
    };
    return false;
  }

  protected cb func OnRelease(evt: ref<inkPointerEvent>) -> Bool {
    if evt.IsAction(n"click") {
      super.OnRelease(evt);
      evt.Handle();
      return true;
    };
    return false;
  }
}

// A slim tab on the right, following the straight part of the beveled tile.
public class SSPaletteTab extends SSPaletteInputButton {
  public static func Build(tile: wref<inkCompoundWidget>) -> ref<SSPaletteTab> {
    let tab = new SSPaletteTab();
    tab.CreateInstance();
    tab.SetText("SKIN");
    tab.m_root.SetAnchor(inkEAnchor.CenterRight);
    tab.m_root.SetAnchorPoint(Vector2(0.0, 0.5));
    tab.m_root.SetAffectsLayoutWhenHidden(false);
    tab.m_root.SetSupportFocus(true);
    tab.m_label.SetFitToContent(false);
    tab.m_label.SetAnchor(inkEAnchor.Centered);
    tab.m_label.SetAnchorPoint(Vector2(0.5, 0.5));
    tab.m_label.SetRenderTransformPivot(Vector2(0.5, 0.5));
    tab.m_label.SetRotation(-90.0);
    tab.m_label.SetFontSize(24);
    tab.m_label.SetInteractive(false);
    tab.Resize(tile);
    return tab;
  }

  public func Resize(tile: wref<inkCompoundWidget>) -> Void {
    if !IsDefined(tile) { return; };
    let size = tile.GetSize();
    let height = SSPaletteUI.Limit(size.Y * 0.68, 64.0, 150.0);
    this.m_root.SetSize(Vector2(42.0, height));
    this.m_root.SetTranslation(2.0, -size.Y * 0.07);
    this.m_label.SetSize(Vector2(height, 40.0));
  }
}

// Blue means applied; red means pointer/keyboard/controller selection.
public class SSPaletteCell extends SSPaletteInputButton {
  private let m_icon: ref<inkImage>;
  private let m_selectedFrame: ref<inkImage>;
  private let m_appliedFrame: ref<inkImage>;
  private let m_applied: Bool;
  private let m_focused: Bool;

  public static func Build(scopeMode: Bool, width: Float, height: Float) -> ref<SSPaletteCell> {
    let cell = new SSPaletteCell();
    cell.CreateInstance();
    cell.Configure(scopeMode, width, height);
    return cell;
  }

  protected func CreateWidgets() {
    super.CreateWidgets();

    this.m_icon = new inkImage();
    this.m_icon.SetName(n"SSFinishThumbnail");
    this.m_icon.SetFitToContent(false);
    this.m_icon.SetAnchor(inkEAnchor.TopCenter);
    this.m_icon.SetAnchorPoint(Vector2(0.5, 0.0));
    this.m_icon.SetMargin(inkMargin(0.0, 5.0, 0.0, 0.0));
    this.m_icon.SetInteractive(false);
    this.m_icon.SetVisible(false);
    this.m_icon.Reparent(this.m_root);

    this.m_selectedFrame = this.MakeFrame(n"SSSelectedFrame", n"MainColors.Red");
    this.m_appliedFrame = this.MakeFrame(n"SSAppliedFrame", n"MainColors.Blue");
    this.m_label.SetInteractive(false);
  }

  private func MakeFrame(name: CName, color: CName) -> ref<inkImage> {
    let frame = new inkImage();
    frame.SetName(name);
    frame.SetAtlasResource(r"base\\gameplay\\gui\\common\\shapes\\atlas_shapes_sync.inkatlas");
    frame.SetTexturePart(n"cell_fg");
    frame.SetNineSliceScale(true);
    frame.SetNineSliceGrid(inkMargin(0.0, 0.0, 10.0, 0.0));
    frame.SetAnchor(inkEAnchor.Fill);
    frame.SetInteractive(false);
    frame.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    frame.BindProperty(n"tintColor", color);
    frame.SetVisible(false);
    frame.Reparent(this.m_root);
    return frame;
  }

  private func Configure(scopeMode: Bool, width: Float, height: Float) -> Void {
    this.m_root.SetSize(Vector2(width, height));
    let aspect: Float = scopeMode ? 1.44 : 2.58;
    let iconWidth = width - 12.0;
    let iconHeight = iconWidth / aspect;
    if iconHeight > height - 33.0 {
      iconHeight = height - 33.0;
      iconWidth = iconHeight * aspect;
    };
    this.m_icon.SetSize(Vector2(iconWidth, iconHeight));
    this.m_label.SetFitToContent(false);
    this.m_label.SetFontSize(scopeMode ? 20 : 24);
    this.m_label.SetSize(Vector2(width - 12.0, 28.0));
    this.m_label.SetAnchor(inkEAnchor.BottomCenter);
    this.m_label.SetAnchorPoint(Vector2(0.5, 1.0));
    this.m_label.SetMargin(inkMargin(0.0, 0.0, 0.0, 3.0));
    this.m_label.SetOverflowPolicy(textOverflowPolicy.DotsEnd);
    this.RefreshFrames();
  }

  public func SetFinish(label: String, id: TweakDBID, applied: Bool) -> Void {
    this.SetText(label);
    this.m_icon.SetVisible(false);
    this.m_icon.SetVisible(SSPaletteThumb.Apply(id, this.m_icon));
    this.m_applied = applied;
    this.RefreshFrames();
  }

  public func SetFocused(focused: Bool) -> Void {
    this.m_focused = focused;
    this.RefreshFrames();
  }

  protected func ApplyHoveredState() {
    super.ApplyHoveredState();
    this.RefreshFrames();
  }

  private func RefreshFrames() -> Void {
    this.m_frame.SetVisible(!this.m_focused && !this.m_applied);
    this.m_selectedFrame.SetVisible(this.m_focused);
    this.m_appliedFrame.SetVisible(this.m_applied);
    this.m_appliedFrame.SetMargin(this.m_focused ? inkMargin(5.0, 5.0, 5.0, 5.0) : inkMargin(0.0, 0.0, 0.0, 0.0));
  }
}

// Inventory-hosted contextual picker. No notification, modal vignette or fade.
// A separate instance is mounted beside an exact live tile and retired on close.
public class SSPalettePopup extends inkCustomController {
  private let m_owner: wref<InventoryWeaponItemChooser>;
  private let m_tile: wref<inkCompoundWidget>;
  private let m_command: ref<SSPaletteCommand>;
  private let m_options: array<ref<SSVariantOption>>;
  private let m_buttons: array<ref<SSPaletteCell>>;
  private let m_pageLabel: ref<inkText>;
  private let m_prev: ref<SSPaletteInputButton>;
  private let m_next: ref<SSPaletteInputButton>;
  private let m_page: Int32;
  private let m_current: TweakDBID;
  private let m_focus: Int32;
  private let m_columns: Int32;
  private let m_rows: Int32;
  private let m_pageSize: Int32;
  private let m_width: Float;
  private let m_height: Float;
  private let m_left: Bool;
  private let m_closing: Bool;

  public func Setup(owner: wref<InventoryWeaponItemChooser>, command: ref<SSPaletteCommand>, options: array<ref<SSVariantOption>>) -> Void {
    this.m_owner = owner;
    this.m_command = command;
    this.m_options = [SSVariantOption.Create("original", "Original appearance")];
    let option: ref<SSVariantOption>;
    for option in options { ArrayPush(this.m_options, option); };
    if command.isScope {
      let scopes = SSRuntimeScopeSystem.Get();
      if IsDefined(scopes) { this.m_current = scopes.Variant(command.scope); };
    } else {
      let weapons = SSRuntimeWeaponSystem.Get();
      if IsDefined(weapons) { this.m_current = weapons.Variant(command.weapon); };
    };
    let i: Int32 = 1;
    while i < ArraySize(this.m_options) {
      if TDBID.Create(this.m_options[i].id) == this.m_current {
        this.m_focus = i;
        break;
      };
      i += 1;
    };
  }

  public func Open(host: wref<gameuiInventoryGameController>, tile: wref<inkCompoundWidget>, openLeft: Bool) -> Bool {
    if !IsDefined(host) || !SSPaletteUI.Visible(tile) { return false; };
    this.m_tile = tile;
    this.m_left = openLeft;
    let size = tile.GetSize();
    this.m_columns = this.m_command.isScope ? 3 : 1;
    this.m_rows = this.m_command.isScope ? 3 : 4;
    this.m_pageSize = this.m_columns * this.m_rows;
    this.m_width = this.m_command.isScope ? SSPaletteUI.Limit(size.X, 150.0, 210.0) : SSPaletteUI.Limit(size.X * 0.85, 320.0, 550.0);
    this.m_height = this.m_command.isScope ? SSPaletteUI.Limit(size.Y, 135.0, 200.0) : SSPaletteUI.Limit(size.Y, 112.0, 185.0);
    this.m_page = this.m_focus / this.m_pageSize;
    this.Reparent(tile, host);
    return IsDefined(this.GetRootWidget());
  }

  protected cb func OnCreate() {
    let root = new inkCanvas();
    root.SetName(n"SSContextPalette");
    let width: Float = Cast<Float>(this.m_columns) * (this.m_width + 6.0) + 10.0;
    let rows = this.m_rows;
    if ArraySize(this.m_options) < this.m_pageSize {
      rows = (ArraySize(this.m_options) + this.m_columns - 1) / this.m_columns;
    };
    root.SetSize(Vector2(width, Cast<Float>(rows) * (this.m_height + 6.0) + 62.0));
    root.SetAnchor(this.m_left ? inkEAnchor.TopLeft : inkEAnchor.TopRight);
    root.SetAnchorPoint(Vector2(this.m_left ? 1.0 : 0.0, 0.0));
    root.SetTranslation(this.m_left ? -8.0 : 50.0, 0.0);
    root.SetInteractive(true);
    root.SetAffectsLayoutWhenHidden(false);
    this.SetRootWidget(root);

    let bg = new inkImage();
    bg.SetName(n"SSPaletteBackground");
    bg.SetAtlasResource(r"base\\gameplay\\gui\\common\\shapes\\atlas_shapes_sync.inkatlas");
    bg.SetTexturePart(n"cell_bg");
    bg.SetNineSliceScale(true);
    bg.SetNineSliceGrid(inkMargin(0.0, 0.0, 10.0, 0.0));
    bg.SetAnchor(inkEAnchor.Fill);
    bg.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    bg.BindProperty(n"tintColor", n"MainColors.Fullscreen_PrimaryBackgroundDarkest");
    bg.SetInteractive(false);
    bg.Reparent(root);

    let frame = new inkImage();
    frame.SetName(n"SSPaletteFrame");
    frame.SetAtlasResource(r"base\\gameplay\\gui\\common\\shapes\\atlas_shapes_sync.inkatlas");
    frame.SetTexturePart(n"cell_fg");
    frame.SetNineSliceScale(true);
    frame.SetNineSliceGrid(inkMargin(0.0, 0.0, 10.0, 0.0));
    frame.SetAnchor(inkEAnchor.Fill);
    frame.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    frame.BindProperty(n"tintColor", n"MainColors.MildRed");
    frame.SetInteractive(false);
    frame.Reparent(root);

    let panel = new inkVerticalPanel();
    panel.SetName(n"SSPaletteGrid");
    panel.SetFitToContent(true);
    panel.SetAnchor(inkEAnchor.TopLeft);
    panel.SetMargin(inkMargin(8.0, 8.0, 8.0, 8.0));
    panel.SetChildMargin(inkMargin(0.0, 0.0, 0.0, 6.0));
    panel.SetInteractive(false);
    panel.Reparent(root);
    let row: ref<inkHorizontalPanel>;
    let cell: ref<SSPaletteCell>;
    let i: Int32 = 0;
    let visibleCells = this.m_pageSize;
    if ArraySize(this.m_options) < visibleCells { visibleCells = rows * this.m_columns; };
    while i < visibleCells {
      if i % this.m_columns == 0 {
        row = new inkHorizontalPanel();
        row.SetFitToContent(true);
        row.SetChildMargin(inkMargin(0.0, 0.0, 6.0, 0.0));
        row.Reparent(panel);
      };
      cell = SSPaletteCell.Build(this.m_command.isScope, this.m_width, this.m_height);
      cell.GetRootWidget().SetAffectsLayoutWhenHidden(true);
      cell.RegisterToCallback(n"OnBtnClick", this, n"OnSSChoose");
      cell.GetRootWidget().RegisterToCallback(n"OnHoverOver", this, n"OnSSHover");
      cell.Reparent(row, this.GetGameController());
      ArrayPush(this.m_buttons, cell);
      i += 1;
    };

    row = new inkHorizontalPanel();
    row.SetFitToContent(true);
    row.SetChildMargin(inkMargin(0.0, 0.0, 8.0, 0.0));
    row.Reparent(panel);
    this.m_prev = SSPaletteInputButton.Small("<", 48.0);
    this.m_prev.RegisterToCallback(n"OnBtnClick", this, n"OnSSPrev");
    this.m_prev.Reparent(row, this.GetGameController());
    this.m_pageLabel = new inkText();
    this.m_pageLabel.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageLabel.SetFontStyle(n"Medium");
    this.m_pageLabel.SetFontSize(24);
    this.m_pageLabel.SetFitToContent(true);
    this.m_pageLabel.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageLabel.Reparent(row);
    this.m_next = SSPaletteInputButton.Small(">", 48.0);
    this.m_next.RegisterToCallback(n"OnBtnClick", this, n"OnSSNext");
    this.m_next.Reparent(row, this.GetGameController());
    let closeButton = SSPaletteInputButton.Small("Close", 100.0);
    closeButton.RegisterToCallback(n"OnBtnClick", this, n"OnSSClose");
    closeButton.Reparent(row, this.GetGameController());
    root.RegisterToCallback(n"OnPress", this, n"OnSSBackground");
    root.RegisterToCallback(n"OnRelease", this, n"OnSSBackground");
    this.DrawPage();
  }

  public func MatchesOwner() -> Bool {
    if this.m_closing || !IsDefined(this.m_owner) || !SSPaletteUI.Visible(this.m_tile) || !SSPaletteUI.Visible(this.GetRootWidget()) { return false; };
    if !Equals(this.m_owner.SSCurrentPaletteTile(this.m_command.isScope), this.m_tile) { return false; };
    let data = this.m_owner.GetModifiedItemData();
    if data.ID != this.m_command.weapon || !SSPaletteItems.Equipped(data.ID) { return false; };
    return !this.m_command.isScope || SSPaletteItems.Scope(data) == this.m_command.scope;
  }

  public func OwnsTarget(target: wref<inkWidget>) -> Bool {
    return SSPaletteUI.Contains(this.GetRootWidget(), target);
  }

  private func DrawPage() -> Void {
    let i: Int32 = 0;
    let index: Int32;
    let id: TweakDBID;
    let applied: Bool;
    let option: ref<SSVariantOption>;
    while i < ArraySize(this.m_buttons) {
      index = this.m_page * this.m_pageSize + i;
      this.m_buttons[i].GetRootWidget().SetVisible(index < ArraySize(this.m_options));
      if index < ArraySize(this.m_options) {
        option = this.m_options[index];
        if Equals(option.id, "original") {
          id = ItemID.GetTDBID(this.m_command.isScope ? this.m_command.scope : this.m_command.weapon);
          applied = !TDBID.IsValid(this.m_current);
        } else {
          id = TDBID.Create(option.id);
          applied = id == this.m_current;
        };
        this.m_buttons[i].SetFinish(option.label, id, applied);
      };
      this.m_buttons[i].SetFocused(index == this.m_focus);
      i += 1;
    };
    this.m_pageLabel.SetText(ToString(this.m_page + 1) + " / " + ToString((ArraySize(this.m_options) + this.m_pageSize - 1) / this.m_pageSize));
    this.m_prev.GetRootWidget().SetVisible(this.m_page > 0);
    this.m_next.GetRootWidget().SetVisible((this.m_page + 1) * this.m_pageSize < ArraySize(this.m_options));
  }

  private func Focus(index: Int32) -> Void {
    if index < 0 || index >= ArraySize(this.m_options) || this.m_closing { return; };
    let page = index / this.m_pageSize;
    this.m_focus = index;
    if page != this.m_page {
      this.m_page = page;
      this.DrawPage();
    } else {
      let i: Int32 = 0;
      while i < ArraySize(this.m_buttons) {
        this.m_buttons[i].SetFocused(this.m_page * this.m_pageSize + i == index);
        i += 1;
      };
    };
  }

  private func IndexForWidget(widget: wref<inkWidget>) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_buttons) {
      if SSPaletteUI.Contains(this.m_buttons[i].GetRootWidget(), widget) { return this.m_page * this.m_pageSize + i; };
      i += 1;
    };
    return -1;
  }

  private func Choose(index: Int32) -> Void {
    if !this.MatchesOwner() || index < 0 || index >= ArraySize(this.m_options) { this.Close(); return; };
    this.m_command.target = this.m_options[index].id;
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.Queue(this.m_command); };
    this.Close();
  }

  public func OwnsAction(evt: ref<inkPointerEvent>) -> Bool {
    if evt.IsAction(n"mouse_left") { return false; };
    if evt.IsAction(n"select") || evt.IsAction(n"proceed") {
      // A genuine cursor click inside the grid still reaches its button.
      return !evt.IsAction(n"click") || !this.OwnsTarget(evt.GetTarget());
    };
    if evt.IsAction(n"click") { return false; };
    return evt.IsAction(n"navigate_left") || evt.IsAction(n"navigate_right")
      || evt.IsAction(n"navigate_up") || evt.IsAction(n"navigate_down")
      || evt.IsAction(n"proceed") || evt.IsAction(n"select") || evt.IsAction(n"cancel");
  }

  public func HandleInput(evt: ref<inkPointerEvent>) -> Bool {
    if !this.OwnsAction(evt) { return false; };
    if !this.MatchesOwner() { this.Close(); return false; };
    if evt.IsAction(n"cancel") { this.Close(); return true; };
    if evt.IsAction(n"select") || evt.IsAction(n"proceed") { this.Choose(this.m_focus); return true; };
    if evt.IsAction(n"navigate_left") { this.Focus(this.m_focus - 1); return true; };
    if evt.IsAction(n"navigate_right") { this.Focus(this.m_focus + 1); return true; };
    if evt.IsAction(n"navigate_up") { this.Focus(this.m_focus - this.m_columns); return true; };
    if evt.IsAction(n"navigate_down") { this.Focus(this.m_focus + this.m_columns); return true; };
    return false;
  }

  protected cb func OnSSHover(evt: ref<inkPointerEvent>) -> Bool {
    this.Focus(this.IndexForWidget(evt.GetTarget()));
    return false;
  }
  protected cb func OnSSChoose(widget: wref<inkWidget>) {
    this.Choose(this.IndexForWidget(widget));
  }
  protected cb func OnSSPrev(widget: wref<inkWidget>) {
    this.Focus((this.m_page - 1) * this.m_pageSize);
  }
  protected cb func OnSSNext(widget: wref<inkWidget>) {
    this.Focus((this.m_page + 1) * this.m_pageSize);
  }
  protected cb func OnSSClose(widget: wref<inkWidget>) { this.Close(); }
  protected cb func OnSSBackground(evt: ref<inkPointerEvent>) -> Bool {
    if evt.IsAction(n"click") || evt.IsAction(n"mouse_left") { evt.Handle(); return true; };
    return false;
  }

  public func Close() -> Void {
    if this.m_closing { return; };
    this.m_closing = true;
    if IsDefined(this.GetRootWidget()) { this.GetRootWidget().SetVisible(false); };
    let service = SSPaletteService.Get();
    // Do not tear down a clicked widget inside its own release callback.
    if IsDefined(service) { service.Retire(this); } else { this.Destroy(); };
  }

  public func Destroy() -> Void {
    SSPaletteUI.Remove(this.GetRootWidget());
  }

  protected cb func OnUninitialize() -> Bool {
    this.m_closing = true;
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.ClearPopup(this); };
    return true;
  }
}
