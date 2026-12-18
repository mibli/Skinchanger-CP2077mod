import Codeware.UI.*

// Several different action names can be emitted for the same menu arrows.
public abstract class SSPaletteInput {
  public static func Direction(evt: ref<inkPointerEvent>) -> Int32 {
    if !IsDefined(evt) { return 0; };
    if evt.IsAction(n"navigate_left") || evt.IsAction(n"left_button") || evt.IsAction(n"UI_MoveLeft") || evt.IsAction(n"dpad_left") { return 1; };
    if evt.IsAction(n"navigate_right") || evt.IsAction(n"right_button") || evt.IsAction(n"UI_MoveRight") || evt.IsAction(n"dpad_right") { return 2; };
    if evt.IsAction(n"navigate_up") || evt.IsAction(n"up_button") || evt.IsAction(n"UI_MoveUp") || evt.IsAction(n"dpad_up") { return 3; };
    if evt.IsAction(n"navigate_down") || evt.IsAction(n"down_button") || evt.IsAction(n"UI_MoveDown") || evt.IsAction(n"dpad_down") { return 4; };
    return 0;
  }
}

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

// A thumbnail is part of the clickable tile, not a separate image above it.
// Keep the two visual states independent: blue is the saved finish; red is
// the hovered/targeted tile. The same tile can show both at once.
public class SSPaletteCell extends SimpleButton {
  private let m_icon: ref<inkImage>;
  private let m_selectedFrame: ref<inkImage>;
  private let m_appliedFrame: ref<inkImage>;
  private let m_applied: Bool;
  private let m_keyFocused: Bool;
  private let m_scopeMode: Bool;
  private let m_iconBox: Vector2;
  private let m_iconPending: Bool;
  private let m_iconAge: Float;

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
    this.m_icon.SetAnchor(inkEAnchor.Centered);
    this.m_icon.SetAnchorPoint(Vector2(0.5, 0.5));
    this.m_icon.SetRenderTransformPivot(Vector2(0.5, 0.5));
    this.m_icon.SetAffectsLayoutWhenHidden(true);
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
    this.m_scopeMode = scopeMode;
    this.m_iconBox = Vector2(width - 10.0, height - 19.0);
    this.m_icon.SetTranslation(0.0, -7.0);
    this.m_label.SetFitToContent(false);
    this.m_label.SetFontSize(scopeMode ? 12 : 14);
    this.m_label.SetSize(Vector2(width - 6.0, 17.0));
    this.m_label.SetAnchor(inkEAnchor.BottomCenter);
    this.m_label.SetAnchorPoint(Vector2(0.5, 1.0));
    this.m_label.SetMargin(inkMargin(0.0, 0.0, 0.0, 1.0));
    this.m_label.SetOverflowPolicy(textOverflowPolicy.DotsEnd);
    this.RefreshFrames();
  }

  public func SetFinish(label: String, id: TweakDBID, applied: Bool) -> Void {
    this.SetText(label);
    this.m_icon.SetVisible(false);
    this.m_icon.SetScale(Vector2(1.0, 1.0));
    this.m_icon.SetFitToContent(true);
    this.m_icon.SetSize(Vector2(0.0, 0.0));
    this.m_iconAge = 0.0;
    this.m_iconPending = SSPaletteThumb.Apply(id, this.m_icon);
    this.m_applied = applied;
    this.RefreshFrames();
  }

  // Give the atlas-backed image a layout pass before measuring it.
  // Uniform render scaling preserves the actual texture aspect.
  public func TickIcon(dt: Float) -> Void {
    if !this.m_iconPending { return; };
    this.m_iconAge += dt;
    if this.m_iconAge < 0.10 { return; };
    let natural = this.m_icon.GetDesiredSize();
    if natural.X > 0.0 && natural.Y > 0.0 {
      let scale = this.m_iconBox.X / natural.X;
      if natural.Y * scale > this.m_iconBox.Y { scale = this.m_iconBox.Y / natural.Y; };
      this.m_icon.SetScale(Vector2(scale, scale));
    } else {
      if this.m_iconAge < 0.30 { return; };
      // Fallback for an atlas whose natural size is not reported by ink.
      let aspect = this.m_scopeMode ? 1.44 : 2.58;
      let w = this.m_iconBox.X;
      let h = w / aspect;
      if h > this.m_iconBox.Y { h = this.m_iconBox.Y; w = h * aspect; };
      this.m_icon.SetFitToContent(false);
      this.m_icon.SetSize(Vector2(w, h));
    };
    this.m_icon.SetVisible(true);
    this.m_iconPending = false;
  }

  protected func ApplyHoveredState() {
    super.ApplyHoveredState();
    this.RefreshFrames();
  }

  public func SetKeyFocus(focused: Bool) -> Void {
    this.m_keyFocused = focused;
    this.RefreshFrames();
  }

  private func RefreshFrames() -> Void {
    let selected = this.IsHovered() || this.m_keyFocused;
    this.m_frame.SetVisible(!selected && !this.m_applied);
    this.m_selectedFrame.SetVisible(selected);
    this.m_appliedFrame.SetVisible(this.m_applied);
    // Keep blue visible inside the red outline when targeting the applied look.
    this.m_appliedFrame.SetMargin(selected ? inkMargin(6.0, 6.0, 6.0, 6.0) : inkMargin(0.0, 0.0, 0.0, 0.0));
  }
}

public class SSContextFooter extends CustomButton {
  private let m_outline: ref<inkRectangle>;

  public static func Build(label: String) -> ref<SSContextFooter> {
    let button = new SSContextFooter();
    button.CreateInstance();
    button.SetText(label);
    return button;
  }

  protected func CreateWidgets() {
    let root = new inkCanvas();
    root.SetInteractive(true);
    this.m_outline = new inkRectangle();
    this.m_outline.SetAnchor(inkEAnchor.Fill);
    this.m_outline.SetInteractive(false);
    this.m_outline.Reparent(root);
    let bg = new inkRectangle();
    bg.SetAnchor(inkEAnchor.Fill);
    bg.SetMargin(inkMargin(1.0, 1.0, 1.0, 1.0));
    bg.SetTintColor(ThemeColors.BlackPearl());
    bg.SetInteractive(false);
    bg.Reparent(root);
    let label = new inkText();
    label.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    label.SetFontStyle(n"Medium");
    label.SetFontSize(18);
    label.SetLetterCase(textLetterCase.UpperCase);
    label.SetHorizontalAlignment(textHorizontalAlignment.Center);
    label.SetVerticalAlignment(textVerticalAlignment.Center);
    label.SetAnchor(inkEAnchor.Fill);
    label.SetTintColor(ThemeColors.Bittersweet());
    label.SetInteractive(false);
    label.Reparent(root);
    this.m_root = root;
    this.m_label = label;
    this.SetRootWidget(root);
    this.ApplyHoveredState();
  }

  protected func ApplyHoveredState() {
    this.m_outline.SetTintColor(this.IsHovered() ? ThemeColors.ElectricBlue() : new HDRColor(0.145098, 0.380392, 0.403922, 1.0));
  }
}

public class SSPalettePopup extends InMenuPopup {
  private let m_command: ref<SSPaletteCommand>;
  private let m_options: array<ref<SSVariantOption>>;
  private let m_buttons: array<ref<SSPaletteCell>>;
  private let m_origin: Vector2;
  private let m_tileSize: Vector2;
  private let m_hostSize: Vector2;
  private let m_columns: Int32;
  private let m_rows: Int32;
  private let m_pageSize: Int32;
  private let m_cellWidth: Float;
  private let m_cellHeight: Float;
  private let m_panelWidth: Float;
  private let m_panelHeight: Float;
  private let m_bodyHeight: Float;
  private let m_closeSent: Bool;
  private let m_closeButtonHeld: Bool;
  private let m_closeAge: Float;
  private let m_pageLabel: ref<inkText>;
  private let m_prev: ref<SSContextFooter>;
  private let m_next: ref<SSContextFooter>;
  private let m_page: Int32;
  private let m_current: TweakDBID;
  private let m_closing: Bool;
  private let m_hidden: Bool;
  private let m_apply: Bool;
  private let m_invalidated: Bool;
  private let m_keyFocus: Int32;
  private let m_keyNav: Bool;
  private let m_input: Int32;
  private let m_captureRegistered: Bool;

  public func Setup(command: ref<SSPaletteCommand>, options: array<ref<SSVariantOption>>, position: Vector2, tileSize: Vector2, hostSize: Vector2) -> Void {
    this.m_command = command;
    this.m_origin = position;
    this.m_tileSize = tileSize;
    this.m_hostSize = hostSize;
    this.m_columns = command.isScope ? 3 : 2;
    this.m_rows = 3;
    this.m_pageSize = this.m_columns * this.m_rows;
    this.m_cellWidth = command.isScope ? 95.0 : 313.0;
    this.m_cellHeight = 98.0;
    this.m_options = [SSVariantOption.Create("original", "Original appearance")];
    let option: ref<SSVariantOption>;
    let count = ArraySize(options);
    if SSPaletteItems.ValidCount(count, command.isScope) {
      for option in options { ArrayPush(this.m_options, option); };
    };
    if command.isScope {
      let scopes = SSRuntimeScopeSystem.Get();
      if IsDefined(scopes) { this.m_current = scopes.Variant(command.scope); };
    } else {
      let weapons = SSRuntimeWeaponSystem.Get();
      if IsDefined(weapons) { this.m_current = weapons.Variant(command.weapon); };
    };
    let i = 1;
    while i < ArraySize(this.m_options) {
      if TDBID.Create(this.m_options[i].id) == this.m_current { this.m_keyFocus = i; break; };
      i += 1;
    };
    this.m_page = this.m_keyFocus / this.m_pageSize;
  }

  private func Limit(value: Float, low: Float, high: Float) -> Float {
    if value < low { return low; };
    if value > high { return high; };
    return value;
  }

  // Keep Codeware's working notification/input isolation, but omit the
  // fullscreen vignette and use a compact panel beside the exact tile.
  protected func CreateVignette() {
    // Restore a full-screen hit-test surface without visible dimming.
    let blocker = new inkRectangle();
    blocker.SetName(n"SSInputShield");
    blocker.SetAnchor(inkEAnchor.Fill);
    blocker.SetTintColor(new HDRColor(0.0, 0.0, 0.0, 0.0));
    blocker.SetInteractive(true);
    blocker.Reparent(this.GetRootCompoundWidget());
  }

  protected func CreateContainer() {
    let root = this.GetRootCompoundWidget();
    // Codeware copies the native notification brackets geometry, including
    // its render scale. Never replace that scale with (1,1).
    let bounds = root.GetSize();
    let rootScale = root.GetScale();
    let unit: Float = 1.0;
    let valid = bounds.X > 0.0 && bounds.Y > 0.0 && this.m_hostSize.X > 0.0 && this.m_hostSize.Y > 0.0;
    let sx: Float = 1.0;
    let sy: Float = 1.0;
    if valid {
      sx = bounds.X / this.m_hostSize.X;
      sy = bounds.Y / this.m_hostSize.Y;
      // The equipped native item tile is 98px high at the reference UI.
      unit = this.Limit(this.m_tileSize.Y * sy / 98.0, 0.5, 4.0);
    };
    let visibleRows = (ArraySize(this.m_options) + this.m_columns - 1) / this.m_columns;
    if visibleRows > this.m_rows { visibleRows = this.m_rows; };
    this.m_panelWidth = Cast<Float>(this.m_columns) * (this.m_cellWidth + 4.0) + 12.0;
    this.m_bodyHeight = Cast<Float>(visibleRows) * (this.m_cellHeight + 4.0) + 8.0;
    this.m_panelHeight = this.m_bodyHeight + 36.0;
    let panel = new inkCanvas();
    panel.SetName(n"SSContextPanel");
    panel.SetSize(Vector2(this.m_panelWidth, this.m_panelHeight));
    panel.SetAnchor(inkEAnchor.TopLeft);
    panel.SetAnchorPoint(Vector2(0.0, 0.0));
    panel.SetRenderTransformPivot(Vector2(0.0, 0.0));
    panel.SetScale(Vector2(unit, unit));
    panel.SetInteractive(true);
    this.m_container = panel;
    panel.Reparent(root);
    this.SetContainerWidget(panel);

    let width = this.m_panelWidth * unit;
    let height = this.m_panelHeight * unit;
    let x = (this.m_origin.X + this.m_tileSize.X + 55.0) * sx;
    let y = this.m_origin.Y * sy;
    let fits = valid && x >= 8.0 * unit && y >= 8.0 * unit && x + width <= bounds.X - 8.0 * unit && y + height <= bounds.Y - 8.0 * unit;
    if fits {
      panel.SetTranslation(x, y);
    } else {
      panel.SetAnchor(inkEAnchor.Centered);
      panel.SetAnchorPoint(Vector2(0.5, 0.5));
      panel.SetRenderTransformPivot(Vector2(0.5, 0.5));
    };
    let service = SSPaletteService.Get();
    if IsDefined(service) {
      service.SetGeometryDiagnostic("tile " + ToString(this.m_origin.X) + "," + ToString(this.m_origin.Y) + " size " + ToString(this.m_tileSize.X) + "x" + ToString(this.m_tileSize.Y)
        + " | host " + ToString(this.m_hostSize.X) + "x" + ToString(this.m_hostSize.Y) + " | popup " + ToString(bounds.X) + "x" + ToString(bounds.Y)
        + " | native scale " + ToString(rootScale.X) + "," + ToString(rootScale.Y) + " | unit " + ToString(unit) + " | contextual " + ToString(fits));
    };
  }

  private func PlaceWidget(widget: wref<inkWidget>, x: Float, y: Float, width: Float, height: Float) -> Void {
    widget.SetAnchor(inkEAnchor.TopLeft);
    widget.SetAnchorPoint(Vector2(0.0, 0.0));
    widget.SetSize(Vector2(width, height));
    widget.SetTranslation(x, y);
  }

  private func PanelRect(x: Float, y: Float, w: Float, h: Float, color: HDRColor) -> Void {
    let rect = new inkRectangle();
    rect.SetTintColor(color);
    rect.SetInteractive(false);
    rect.Reparent(this.m_container);
    this.PlaceWidget(rect, x, y, w, h);
  }

  private func Text(label: String, size: Int32) -> ref<inkText> {
    let text = new inkText();
    text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    text.SetFontStyle(n"Medium");
    text.SetFontSize(size);
    text.SetText(label);
    text.SetInteractive(false);
    text.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    text.BindProperty(n"tintColor", n"MainColors.Red");
    text.Reparent(this.m_container);
    return text;
  }

  private func FooterButton(label: String, callback: CName, x: Float, width: Float) -> ref<SSContextFooter> {
    let button = SSContextFooter.Build(label);
    button.RegisterToCallback(n"OnBtnClick", this, callback);
    button.Reparent(this.m_container, this.GetGameController());
    this.PlaceWidget(button.GetRootWidget(), x, this.m_bodyHeight + 5.0, width, 28.0);
    return button;
  }

  protected cb func OnCreate() {
    super.OnCreate();
    // Rectangular body, restrained side rails, separate footer controls.
    this.PanelRect(0.0, 0.0, this.m_panelWidth, this.m_bodyHeight, ThemeColors.RedOxide());
    this.PanelRect(1.0, 1.0, this.m_panelWidth - 2.0, this.m_bodyHeight - 2.0, ThemeColors.BlackPearl());
    this.PanelRect(2.0, 2.0, 3.0, this.m_bodyHeight - 4.0, new HDRColor(0.30, 0.09, 0.10, 0.65));
    this.PanelRect(this.m_panelWidth - 5.0, 2.0, 3.0, this.m_bodyHeight - 4.0, new HDRColor(0.30, 0.09, 0.10, 0.65));
    let cell: ref<SSPaletteCell>;
    let i = 0;
    let visible = ArraySize(this.m_options);
    if visible > this.m_pageSize { visible = this.m_pageSize; };
    while i < visible {
      cell = SSPaletteCell.Build(this.m_command.isScope, this.m_cellWidth, this.m_cellHeight);
      cell.RegisterToCallback(n"OnBtnClick", this, n"OnSSChoose");
      cell.Reparent(this.m_container, this.GetGameController());
      this.PlaceWidget(cell.GetRootWidget(), 8.0 + Cast<Float>(i % this.m_columns) * (this.m_cellWidth + 4.0),
        6.0 + Cast<Float>(i / this.m_columns) * (this.m_cellHeight + 4.0), this.m_cellWidth, this.m_cellHeight);
      ArrayPush(this.m_buttons, cell);
      i += 1;
    };
    this.m_prev = this.FooterButton("<", n"OnSSPrev", 0.0, 28.0);
    this.m_pageLabel = this.Text("", 18);
    this.m_pageLabel.SetHorizontalAlignment(textHorizontalAlignment.Center);
    this.m_pageLabel.SetVerticalAlignment(textVerticalAlignment.Center);
    this.PlaceWidget(this.m_pageLabel, 32.0, this.m_bodyHeight + 5.0, 54.0, 28.0);
    this.m_next = this.FooterButton(">", n"OnSSNext", 90.0, 28.0);
    this.FooterButton("Close", n"OnSSClose", this.m_panelWidth - 90.0, 90.0);
    this.DrawPage();
  }

  // A fast contextual reveal, not the standard half-second modal fade.
  protected cb func OnShow() {
    let alpha = new inkAnimTransparency();
    alpha.SetStartTransparency(0.0);
    alpha.SetEndTransparency(1.0);
    alpha.SetDuration(0.08);
    let animation = new inkAnimDef();
    animation.AddInterpolator(alpha);
    this.m_transitionAnimProxy = this.GetRootWidget().PlayAnimation(animation);
    this.m_transitionAnimProxy.RegisterToCallback(inkanimEventType.OnFinish, this, n"OnShowFinish");
  }

  protected cb func OnHide() {
    let alpha = new inkAnimTransparency();
    alpha.SetStartTransparency(1.0);
    alpha.SetEndTransparency(0.0);
    alpha.SetDuration(0.06);
    let animation = new inkAnimDef();
    animation.AddInterpolator(alpha);
    this.m_transitionAnimProxy = this.GetRootWidget().PlayAnimation(animation);
    this.m_transitionAnimProxy.RegisterToCallback(inkanimEventType.OnFinish, this, n"OnHideFinish");
  }

  private func DrawPage() -> Void {
    let i: Int32 = 0;
    let index: Int32;
    let id: TweakDBID;
    let current: Bool;
    let option: ref<SSVariantOption>;
    while i < ArraySize(this.m_buttons) {
      index = this.m_page * this.m_pageSize + i;
      this.m_buttons[i].GetRootWidget().SetVisible(index < ArraySize(this.m_options));
      if index < ArraySize(this.m_options) {
        option = this.m_options[index];
        if Equals(option.id, "original") {
          id = ItemID.GetTDBID(this.m_command.isScope ? this.m_command.scope : this.m_command.weapon);
          current = !TDBID.IsValid(this.m_current);
        } else {
          id = TDBID.Create(option.id);
          current = id == this.m_current;
        };
        this.m_buttons[i].SetFinish(option.label, id, current);
      };
      this.m_buttons[i].SetKeyFocus(this.m_keyNav && index == this.m_keyFocus);
      i += 1;
    };
    this.m_pageLabel.SetText(ToString(this.m_page + 1) + " / " + ToString((ArraySize(this.m_options) + this.m_pageSize - 1) / this.m_pageSize));
    this.m_prev.GetRootWidget().SetVisible(this.m_page > 0);
    this.m_next.GetRootWidget().SetVisible((this.m_page + 1) * this.m_pageSize < ArraySize(this.m_options));
    this.m_pageLabel.SetVisible(ArraySize(this.m_options) > this.m_pageSize);
  }

  // Register only while this popup exists, before native inventory dispatch.
  // Never construct, destroy or redraw widgets in the input callbacks.
  protected cb func OnAttach() {
    super.OnAttach();
    if !this.m_captureRegistered {
      this.RegisterToGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPrePress");
      this.RegisterToGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPreRelease");
      this.RegisterToGlobalInputCallback(n"OnPreOnHold", this, n"OnSSPreRepeat");
      this.RegisterToGlobalInputCallback(n"OnPreOnRepeat", this, n"OnSSPreRepeat");
      this.m_captureRegistered = true;
    };
    if this.m_closing || this.m_invalidated { this.TrySendClose(); };
  }

  private func UnregisterCapture() -> Void {
    if !this.m_captureRegistered { return; };
    this.m_captureRegistered = false;
    if IsDefined(this.GetGameController()) {
      this.UnregisterFromGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPrePress");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPreRelease");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnHold", this, n"OnSSPreRepeat");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnRepeat", this, n"OnSSPreRepeat");
    };
  }

  private func InputAction(evt: ref<inkPointerEvent>) -> Int32 {
    if !IsDefined(evt) || evt.IsAction(n"click") || evt.IsAction(n"mouse_left") { return 0; };
    let direction = SSPaletteInput.Direction(evt);
    if direction > 0 { return direction; };
    if evt.IsAction(n"proceed") || evt.IsAction(n"select") { return 5; };
    if evt.IsAction(n"cancel") || evt.IsAction(n"back") || evt.IsAction(n"cancel_popup") { return 6; };
    return 0;
  }

  // phase: 1 = initial press, 2 = release, 3 = hold/repeat.
  private func Capture(evt: ref<inkPointerEvent>, phase: Int32) -> Bool {
    if this.m_invalidated || (!this.m_closing && !this.IsTopPopup()) { return false; };
    let action = this.InputAction(evt);
    if action == 0 { return false; };
    if action >= 5 {
      if phase == 1 { this.m_closeButtonHeld = true; };
      if phase == 2 { this.m_closeButtonHeld = false; };
    };
    if phase == 1 && !this.m_closing && !evt.IsConsumed() { this.m_input = action; };
    evt.Consume();
    evt.Handle();
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.RecordConsumed(); };
    return true;
  }

  protected cb func OnSSPrePress(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, 1); }
  protected cb func OnSSPreRelease(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, 2); }
  protected cb func OnSSPreRepeat(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, 3); }

  protected cb func OnGlobalReleaseInput(evt: ref<inkPointerEvent>) -> Bool {
    if this.Capture(evt, 2) { return true; };
    if !this.m_closing && !this.m_invalidated && this.IsTopPopup() && !evt.IsHandled()
      && (evt.IsAction(n"click") || evt.IsAction(n"mouse_left"))
      && !SSPaletteUI.Contains(this.m_container, evt.GetTarget()) {
      this.m_input = 6;
      evt.Consume();
      evt.Handle();
      return true;
    };
    return super.OnGlobalReleaseInput(evt);
  }

  public func QueueRawKey(key: EInputKey) -> Void {
    if this.m_closing || this.m_invalidated || !IsDefined(this.GetRootWidget()) || !this.IsTopPopup() { return; };
    if Equals(key, EInputKey.IK_Left) { this.m_input = 1; };
    if Equals(key, EInputKey.IK_Right) { this.m_input = 2; };
    if Equals(key, EInputKey.IK_Up) { this.m_input = 3; };
    if Equals(key, EInputKey.IK_Down) { this.m_input = 4; };
    if Equals(key, EInputKey.IK_Enter) { this.m_closeButtonHeld = false; this.m_input = 5; };
    if Equals(key, EInputKey.IK_C) || Equals(key, EInputKey.IK_Escape) { this.m_closeButtonHeld = false; this.m_input = 6; };
  }

  public func TickInput(dt: Float) -> Void {
    if !this.m_closing {
      let cell: ref<SSPaletteCell>;
      for cell in this.m_buttons { cell.TickIcon(dt); };
    };
    let action = this.m_input;
    this.m_input = 0;
    if this.m_closing {
      if !this.m_closeSent {
        this.m_closeAge += dt;
        this.TrySendClose();
      };
      return;
    };
    if action == 0 || this.m_invalidated || !IsDefined(this.GetRootWidget()) || !this.IsTopPopup() { return; };
    if action == 6 { this.Close(); return; };
    let count = ArraySize(this.m_options);
    if count <= 0 { return; };
    if this.m_keyFocus / this.m_pageSize != this.m_page { this.m_keyFocus = this.m_page * this.m_pageSize; };
    if action == 5 {
      if this.m_keyFocus >= 0 && this.m_keyFocus < count {
        this.m_command.target = this.m_options[this.m_keyFocus].id;
        this.m_apply = true;
        this.Close();
      };
      return;
    };
    if action == 1 { this.m_keyFocus -= 1; };
    if action == 2 { this.m_keyFocus += 1; };
    if action == 3 { this.m_keyFocus -= this.m_columns; };
    if action == 4 { this.m_keyFocus += this.m_columns; };
    if this.m_keyFocus < 0 { this.m_keyFocus = 0; };
    if this.m_keyFocus >= count { this.m_keyFocus = count - 1; };
    this.m_keyNav = true;
    if this.m_keyFocus / this.m_pageSize != this.m_page {
      this.m_page = this.m_keyFocus / this.m_pageSize;
      this.DrawPage();
    } else {
      let i = 0;
      while i < ArraySize(this.m_buttons) {
        this.m_buttons[i].SetKeyFocus(this.m_page * this.m_pageSize + i == this.m_keyFocus);
        i += 1;
      };
    };
  }

  protected cb func OnSSPrev(widget: wref<inkWidget>) {
    if !this.m_closing && this.m_page > 0 { this.m_page -= 1; this.m_keyNav = false; this.DrawPage(); };
  }
  protected cb func OnSSNext(widget: wref<inkWidget>) {
    if !this.m_closing && (this.m_page + 1) * this.m_pageSize < ArraySize(this.m_options) { this.m_page += 1; this.m_keyNav = false; this.DrawPage(); };
  }
  protected cb func OnSSClose(widget: wref<inkWidget>) { this.Close(); }

  protected cb func OnSSChoose(widget: wref<inkWidget>) {
    if this.m_closing || this.m_invalidated { return; };
    let i: Int32 = 0;
    let index: Int32;
    let current: wref<inkWidget>;
    while i < ArraySize(this.m_buttons) {
      current = widget;
      let depth = 0;
      while IsDefined(current) && depth < 64 {
        if Equals(current, this.m_buttons[i].GetRootWidget()) {
          index = this.m_page * this.m_pageSize + i;
          if index < ArraySize(this.m_options) {
            this.m_command.target = this.m_options[index].id;
            this.m_apply = true;
            this.Close();
          };
          return;
        };
        current = current.GetParentWidget();
        depth += 1;
      };
      i += 1;
    };
  }

  public func Invalidate() -> Void { this.m_apply = false; this.m_invalidated = true; this.m_input = 0; }

  public func Cancel() -> Void {
    this.m_apply = false;
    this.m_invalidated = true;
    this.Close();
    this.TrySendClose();
  }

  private func TrySendClose() -> Void {
    if this.m_closeSent || !IsDefined(this.GetRootWidget()) { return; };
    let service = SSPaletteService.Get();
    // The visual response starts on press. Keep the notification/input
    // ownership until the closing key's release has been consumed.
    let held = this.m_closeButtonHeld || (IsDefined(service) && service.HasClosingKeyHeld());
    if held && this.m_closeAge < 0.85 && !this.m_invalidated {
      if IsDefined(this.m_container) { this.m_container.SetOpacity(0.0); this.m_container.SetInteractive(false); };
      return;
    };
    this.m_closeSent = true;
    super.Close();
  }

  public func Close() {
    if this.m_closing { return; };
    this.m_closing = true;
  }

  protected cb func OnShowFinish(animProxy: ref<inkAnimProxy>) -> Bool {
    if this.m_closing { return true; };
    return super.OnShowFinish(animProxy);
  }

  protected cb func OnHidden() {
    if this.m_hidden { return; };
    this.m_hidden = true;
    this.UnregisterCapture();
    super.OnHidden();
    let service = SSPaletteService.Get();
    if IsDefined(service) {
      if this.m_apply { service.Queue(this.m_command); };
      service.ClearPopup(this);
    };
  }
  protected cb func OnUninitialize() -> Bool {
    // Cancelled popups never enqueue an application.
    this.UnregisterCapture();
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.ClearPopup(this); };
    return true;
  }
}
