import Codeware.UI.*

// Several different action names can be emitted for the same menu arrows.
public abstract class SSPaletteInput {
  public static func Wheel(evt: ref<inkPointerEvent>) -> Int32 {
    if !IsDefined(evt) { return 0; };
    if evt.IsAction(n"MouseWheelUp") || evt.IsAction(n"mouse_wheel_up") || evt.IsAction(n"scroll_up") { return -1; };
    if evt.IsAction(n"MouseWheelDown") || evt.IsAction(n"mouse_wheel_down") || evt.IsAction(n"scroll_down") { return 1; };
    if evt.IsAction(n"MouseWheel") && evt.GetAxisData() != 0.0 { return evt.GetAxisData() > 0.0 ? -1 : 1; };
    return 0;
  }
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

// Draw a small clipped-corner surface using ink rectangles. The only
// stepped edges are the 1-reference-pixel bevels, so no extra atlas is needed.
public abstract class SSPaletteShapes {
  public static func Rect(parent: wref<inkCompoundWidget>, x: Float, y: Float, w: Float, h: Float, tint: HDRColor) -> ref<inkRectangle> {
    let rect = new inkRectangle();
    rect.SetAnchor(inkEAnchor.TopLeft);
    rect.SetAnchorPoint(Vector2(0.0, 0.0));
    rect.SetSize(Vector2(w, h));
    rect.SetTranslation(x, y);
    rect.SetTintColor(tint);
    rect.SetInteractive(false);
    rect.Reparent(parent);
    return rect;
  }

  public static func Bevel(parent: wref<inkCompoundWidget>, x: Float, y: Float, w: Float, h: Float, leftCut: Int32, rightCut: Int32, tint: HDRColor, out parts: array<ref<inkRectangle>>) -> Void {
    let cut = leftCut > rightCut ? leftCut : rightCut;
    let top = h - Cast<Float>(cut);
    ArrayPush(parts, SSPaletteShapes.Rect(parent, x, y, w, top, tint));
    let i = 0;
    while i < cut {
      let left = leftCut - cut + i + 1;
      let right = rightCut - cut + i + 1;
      if left < 0 { left = 0; };
      if right < 0 { right = 0; };
      ArrayPush(parts, SSPaletteShapes.Rect(parent, x + Cast<Float>(left), y + top + Cast<Float>(i), w - Cast<Float>(left + right), 1.0, tint));
      i += 1;
    };
  }

  public static func Paint(parts: array<ref<inkRectangle>>, tint: HDRColor, visible: Bool) -> Void {
    let rect: ref<inkRectangle>;
    for rect in parts { rect.SetTintColor(tint); rect.SetVisible(visible); };
  }
}

// A single appearance tile. One focus state is shared by pointer and keyboard;
// the applied state uses its own thicker outline and cyan corner accents.
public class SSPaletteCell extends CustomButton {
  private let m_icon: ref<inkImage>;
  private let m_outline: array<ref<inkRectangle>>;
  private let m_plainFill: array<ref<inkRectangle>>;
  private let m_appliedFill: array<ref<inkRectangle>>;
  private let m_marks: array<ref<inkRectangle>>;
  private let m_applied: Bool;
  private let m_keyFocused: Bool;
  private let m_scopeMode: Bool;
  private let m_iconBox: Vector2;
  private let m_iconPending: Bool;
  private let m_iconAge: Float;
  private let m_lastId: TweakDBID;

  public static func Build(scopeMode: Bool, width: Float, height: Float) -> ref<SSPaletteCell> {
    let cell = new SSPaletteCell();
    cell.CreateInstance();
    cell.Configure(scopeMode, width, height);
    return cell;
  }

  protected func CreateWidgets() {
    let root = new inkCanvas();
    root.SetInteractive(true);
    this.m_root = root;
    this.SetRootWidget(root);
  }

  private func Configure(scopeMode: Bool, width: Float, height: Float) -> Void {
    this.m_root.SetSize(Vector2(width, height));
    this.m_scopeMode = scopeMode;
    this.m_iconBox = Vector2(width - 10.0, height - 10.0);
    let dark = new HDRColor(0.058824, 0.054902, 0.086275, 1.0);
    let accent = new HDRColor(0.286275, 1.0, 1.0, 1.0);
    SSPaletteShapes.Bevel(this.m_root, 0.0, 0.0, width, height, 0, 17, dark, this.m_outline);
    SSPaletteShapes.Bevel(this.m_root, 2.0, 2.0, width - 3.0, height - 3.0, 0, 17, dark, this.m_plainFill);
    SSPaletteShapes.Bevel(this.m_root, 3.0, 3.0, width - 5.0, height - 5.0, 0, 16, dark, this.m_appliedFill);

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

    ArrayPush(this.m_marks, SSPaletteShapes.Rect(this.m_root, width - 8.0, 0.0, 8.0, 4.0, accent));
    ArrayPush(this.m_marks, SSPaletteShapes.Rect(this.m_root, width - 4.0, 0.0, 4.0, 8.0, accent));
    // Filled diagonal mark, specified relative to bottom right:
    // (2,15), (2,23), (22,3), (14,3).
    let y = 3;
    while y < 23 {
      let lo = 17 - y;
      if lo < 2 { lo = 2; };
      let hi = 25 - y;
      ArrayPush(this.m_marks, SSPaletteShapes.Rect(this.m_root, width - Cast<Float>(hi), height - Cast<Float>(y) - 1.0, Cast<Float>(hi - lo), 1.0, accent));
      y += 1;
    };
    this.RefreshFrames();
  }

  public func SetFinish(id: TweakDBID, applied: Bool) -> Void {
    if !Equals(this.m_lastId, id) {
      this.m_lastId = id;
      this.m_icon.SetVisible(false);
      this.m_icon.SetScale(Vector2(1.0, 1.0));
      this.m_icon.SetFitToContent(true);
      this.m_icon.SetSize(Vector2(0.0, 0.0));
      this.m_iconAge = 0.0;
      this.m_iconPending = SSPaletteThumb.Apply(id, this.m_icon);
    };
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

  public func SetKeyFocus(focused: Bool) -> Void {
    if Equals(this.m_keyFocused, focused) { return; };
    this.m_keyFocused = focused;
    this.RefreshFrames();
  }

  private func RefreshFrames() -> Void {
    let border = this.m_applied
      ? (this.m_keyFocused ? new HDRColor(0.286275, 1.0, 1.0, 1.0) : new HDRColor(0.141176, 0.364706, 0.384314, 1.0))
      : (this.m_keyFocused ? new HDRColor(0.874510, 0.274510, 0.250980, 1.0) : new HDRColor(0.349020, 0.105882, 0.101961, 1.0));
    let bg = this.m_applied
      ? (this.m_keyFocused ? new HDRColor(0.078431, 0.121569, 0.145098, 1.0) : new HDRColor(0.058824, 0.054902, 0.086275, 1.0))
      : (this.m_keyFocused ? new HDRColor(0.113725, 0.058824, 0.094118, 1.0) : new HDRColor(0.058824, 0.054902, 0.086275, 1.0));
    SSPaletteShapes.Paint(this.m_outline, border, true);
    SSPaletteShapes.Paint(this.m_plainFill, bg, !this.m_applied);
    SSPaletteShapes.Paint(this.m_appliedFill, bg, this.m_applied);
    SSPaletteShapes.Paint(this.m_marks, new HDRColor(0.286275, 1.0, 1.0, 1.0), this.m_applied);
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
    label.SetTranslation(0.0, 1.0);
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
  private let m_skinLabel: ref<inkText>;
  private let m_scrollThumb: ref<inkRectangle>;
  private let m_scrollZones: array<ref<inkCanvas>>;
  private let m_gridHeight: Float;
  private let m_scrollHeight: Float;
  private let m_firstRow: Int32;
  private let m_maxRow: Int32;
  private let m_appliedIndex: Int32;
  private let m_lastHovered: Int32;
  private let m_lastLabel: Int32;
  private let m_lastLabelFocused: Bool;
  private let m_scrollDragging: Bool;
  private let m_scrollDragOffset: Int32;
  private let m_scrollRequested: Bool;
  private let m_requestedRow: Int32;
  private let m_scrollDelta: Int32;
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
    this.m_appliedIndex = this.m_keyFocus;
    this.m_lastHovered = -1;
    this.m_lastLabel = -1;
    let totalRows = (ArraySize(this.m_options) + this.m_columns - 1) / this.m_columns;
    this.m_maxRow = totalRows - this.m_rows;
    if this.m_maxRow < 0 { this.m_maxRow = 0; };
    this.m_firstRow = this.m_keyFocus / this.m_columns - this.m_rows + 1;
    if this.m_firstRow < 0 { this.m_firstRow = 0; };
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
    let blocker = new inkCanvas();
    blocker.SetName(n"SSInputShield");
    blocker.SetAnchor(inkEAnchor.Fill);
    blocker.SetSize(this.GetRootCompoundWidget().GetSize());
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
    this.m_gridHeight = Cast<Float>(visibleRows) * (this.m_cellHeight + 4.0) - 4.0;
    this.m_panelWidth = 23.0 + Cast<Float>(this.m_columns) * (this.m_cellWidth + 4.0) - 4.0 + (this.m_maxRow > 0 ? 17.0 : 7.0);
    this.m_bodyHeight = 6.0 + this.m_gridHeight + 12.0 + 18.0 + 14.0;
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

  private func DrawWindow() -> Void {
    let edge = new HDRColor(0.941176, 0.298039, 0.274510, 1.0);
    let fill = new HDRColor(0.058824, 0.054902, 0.086275, 1.0);
    let parts: array<ref<inkRectangle>>;
    SSPaletteShapes.Bevel(this.m_container, 1.0, 1.0, this.m_panelWidth - 2.0, this.m_bodyHeight - 2.0, 6, 25, fill, parts);
    let rect: ref<inkRectangle>;
    for rect in parts { rect.SetOpacity(0.88); };
    ArrayClear(parts);
    SSPaletteShapes.Bevel(this.m_container, 1.0, 1.0, 14.0, this.m_bodyHeight - 2.0, 6, 0, edge, parts);
    for rect in parts { rect.SetOpacity(0.23); };
    this.PanelRect(16.0, 1.0, 1.0, this.m_bodyHeight - 2.0, new HDRColor(0.494118, 0.164706, 0.156863, 1.0));
    // Border only: keep the translucent backdrop independent of its outline.
    this.PanelRect(0.0, 0.0, this.m_panelWidth, 1.0, edge);
    this.PanelRect(0.0, 0.0, 1.0, this.m_bodyHeight - 7.0, edge);
    this.PanelRect(this.m_panelWidth - 1.0, 0.0, 1.0, this.m_bodyHeight - 26.0, edge);
    this.PanelRect(7.0, this.m_bodyHeight - 1.0, this.m_panelWidth - 33.0, 1.0, edge);
    let i = 0;
    while i < 7 {
      this.PanelRect(Cast<Float>(i), this.m_bodyHeight - 7.0 + Cast<Float>(i), 1.0, 1.0, edge);
      i += 1;
    };
    i = 0;
    while i < 26 {
      this.PanelRect(this.m_panelWidth - 1.0 - Cast<Float>(i), this.m_bodyHeight - 26.0 + Cast<Float>(i), 1.0, 1.0, edge);
      i += 1;
    };
  }

  private func CreateScrollbar() -> Void {
    if this.m_maxRow <= 0 { return; };
    this.m_scrollHeight = this.m_gridHeight;
    let x = this.m_panelWidth - 9.0;
    this.PanelRect(x, 6.0, 4.0, this.m_scrollHeight, new HDRColor(0.223529, 0.066667, 0.078431, 1.0));
    this.m_scrollThumb = SSPaletteShapes.Rect(this.m_container, x, 6.0, 4.0, this.m_scrollHeight, new HDRColor(1.0, 0.376471, 0.345098, 1.0));
    // Invisible hit zones make the 4px track easier to grab and avoid
    // coordinate conversion while the menu's UI scale is active.
    let i = 0;
    let segment = this.m_scrollHeight / Cast<Float>(this.m_maxRow + 1);
    while i <= this.m_maxRow {
      let zone = new inkCanvas();
      zone.SetInteractive(true);
      zone.Reparent(this.m_container);
      this.PlaceWidget(zone, x - 4.0, 6.0 + Cast<Float>(i) * segment, 12.0, segment);
      zone.RegisterToCallback(n"OnPress", this, n"OnSSScrollPress");
      zone.RegisterToCallback(n"OnEnter", this, n"OnSSScrollEnter");
      ArrayPush(this.m_scrollZones, zone);
      i += 1;
    };
  }

  private func UpdateScrollbar() -> Void {
    if !IsDefined(this.m_scrollThumb) || this.m_maxRow <= 0 { return; };
    let height = this.m_scrollHeight * Cast<Float>(this.m_rows) / Cast<Float>(this.m_maxRow + this.m_rows);
    if height < 14.0 { height = 14.0; };
    let y = 6.0 + (this.m_scrollHeight - height) * Cast<Float>(this.m_firstRow) / Cast<Float>(this.m_maxRow);
    this.PlaceWidget(this.m_scrollThumb, this.m_panelWidth - 9.0, y, 4.0, height);
  }

  private func QueueScrollZone(evt: ref<inkPointerEvent>) -> Void {
    let i = 0;
    while i < ArraySize(this.m_scrollZones) {
      if Equals(evt.GetTarget(), this.m_scrollZones[i]) {
        this.m_requestedRow = i - this.m_scrollDragOffset;
        this.m_scrollRequested = true;
        return;
      };
      i += 1;
    };
  }

  protected cb func OnSSScrollPress(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_closing || !evt.IsAction(n"click") { return false; };
    this.m_scrollDragging = true;
    this.m_scrollDragOffset = 0;
    let i = 0;
    let segment = this.m_scrollHeight / Cast<Float>(this.m_maxRow + 1);
    let thumbTop = this.m_scrollThumb.GetTranslation().Y - 6.0;
    let thumbBottom = thumbTop + this.m_scrollThumb.GetSize().Y;
    while i < ArraySize(this.m_scrollZones) {
      if Equals(evt.GetTarget(), this.m_scrollZones[i]) && Cast<Float>(i + 1) * segment > thumbTop && Cast<Float>(i) * segment < thumbBottom {
        this.m_scrollDragOffset = i - this.m_firstRow;
        break;
      };
      i += 1;
    };
    this.QueueScrollZone(evt);
    evt.Handle();
    return true;
  }

  protected cb func OnSSScrollEnter(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_scrollDragging && !this.m_closing { this.QueueScrollZone(evt); };
    return false;
  }

  protected cb func OnCreate() {
    super.OnCreate();
    this.DrawWindow();
    let cell: ref<SSPaletteCell>;
    let i = 0;
    let visible = ArraySize(this.m_options);
    if visible > this.m_pageSize { visible = this.m_pageSize; };
    while i < visible {
      cell = SSPaletteCell.Build(this.m_command.isScope, this.m_cellWidth, this.m_cellHeight);
      cell.RegisterToCallback(n"OnBtnClick", this, n"OnSSChoose");
      cell.Reparent(this.m_container, this.GetGameController());
      this.PlaceWidget(cell.GetRootWidget(), 23.0 + Cast<Float>(i % this.m_columns) * (this.m_cellWidth + 4.0),
        6.0 + Cast<Float>(i / this.m_columns) * (this.m_cellHeight + 4.0), this.m_cellWidth, this.m_cellHeight);
      ArrayPush(this.m_buttons, cell);
      i += 1;
    };
    this.CreateScrollbar();
    this.m_skinLabel = this.Text("", 17);
    this.m_skinLabel.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    this.m_skinLabel.SetHorizontalAlignment(textHorizontalAlignment.Left);
    this.m_skinLabel.SetVerticalAlignment(textVerticalAlignment.Center);
    this.m_skinLabel.SetOverflowPolicy(textOverflowPolicy.DotsEnd);
    this.PlaceWidget(this.m_skinLabel, 32.0, 6.0 + this.m_gridHeight + 12.0, this.m_panelWidth - 43.0, 18.0);
    this.FooterButton("Close", n"OnSSClose", this.m_panelWidth - 90.0, 90.0);
    this.DrawRows();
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

  private func DrawRows() -> Void {
    let i = 0;
    let index: Int32;
    let id: TweakDBID;
    let current: Bool;
    let option: ref<SSVariantOption>;
    while i < ArraySize(this.m_buttons) {
      index = this.m_firstRow * this.m_columns + i;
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
        this.m_buttons[i].SetFinish(id, current);
      };
      i += 1;
    };
    this.UpdateScrollbar();
    this.RefreshFocus();
  }

  private func RefreshFocus() -> Void {
    if !IsDefined(this.m_skinLabel) { return; };
    let hovered = -1;
    let hoveredSlot = -1;
    let start = this.m_firstRow * this.m_columns;
    let i = 0;
    while i < ArraySize(this.m_buttons) {
      if start + i < ArraySize(this.m_options) && this.m_buttons[i].IsHovered() {
        hovered = start + i;
        hoveredSlot = i;
      };
      i += 1;
    };
    if hoveredSlot != this.m_lastHovered {
      this.m_lastHovered = hoveredSlot;
      if hovered >= 0 { this.m_keyNav = false; this.m_keyFocus = hovered; };
    };
    let focused = this.m_keyNav ? this.m_keyFocus : hovered;
    i = 0;
    while i < ArraySize(this.m_buttons) {
      this.m_buttons[i].SetKeyFocus(start + i == focused);
      i += 1;
    };
    let index = focused >= 0 ? focused : this.m_appliedIndex;
    let red = focused >= 0 && index != this.m_appliedIndex;
    if index != this.m_lastLabel || !Equals(red, this.m_lastLabelFocused) {
      this.m_lastLabel = index;
      this.m_lastLabelFocused = red;
      if index >= 0 && index < ArraySize(this.m_options) {
        this.m_skinLabel.SetText(this.m_options[index].label);
        this.m_skinLabel.SetTintColor(red ? new HDRColor(0.835294, 0.274510, 0.243137, 1.0) : new HDRColor(0.333333, 0.862745, 0.898039, 1.0));
      };
    };
  }

  private func ScrollTo(row: Int32) -> Void {
    if row < 0 { row = 0; };
    if row > this.m_maxRow { row = this.m_maxRow; };
    if row == this.m_firstRow { return; };
    this.m_firstRow = row;
    this.m_keyNav = false;
    this.m_lastHovered = -1;
    let start = row * this.m_columns;
    if this.m_keyFocus < start { this.m_keyFocus = start; };
    if this.m_keyFocus >= start + this.m_pageSize { this.m_keyFocus = start + this.m_pageSize - 1; };
    this.DrawRows();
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
      this.RegisterToGlobalInputCallback(n"OnPreOnAxis", this, n"OnSSWheel");
      this.RegisterToGlobalInputCallback(n"OnPreOnRelative", this, n"OnSSWheel");
      this.m_captureRegistered = true;
    };
    if this.m_closing || this.m_invalidated { this.TrySendClose(); };
  }

  private func UnregisterCapture() -> Void {
    if !this.m_captureRegistered { return; };
    this.m_captureRegistered = false;
    if IsDefined(this.GetGameController()) {
      this.UnregisterFromGlobalInputCallback(n"OnPreOnAxis", this, n"OnSSWheel");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnRelative", this, n"OnSSWheel");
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
    let wheel = SSPaletteInput.Wheel(evt);
    if wheel != 0 {
      if phase == 1 && !this.m_closing { this.m_scrollDelta = wheel; };
      evt.Consume();
      evt.Handle();
      return true;
    };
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
  protected cb func OnSSPreRelease(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_scrollDragging && (evt.IsAction(n"click") || evt.IsAction(n"mouse_left")) {
      this.m_scrollDragging = false;
      evt.Consume();
      evt.Handle();
      return true;
    };
    return this.Capture(evt, 2);
  }
  protected cb func OnSSPreRepeat(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, 3); }

  protected cb func OnSSWheel(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_closing || this.m_invalidated || !this.IsTopPopup() { return false; };
    let wheel = SSPaletteInput.Wheel(evt);
    if wheel == 0 { return false; };
    this.m_scrollDelta = wheel;
    evt.Consume();
    evt.Handle();
    return true;
  }

  protected cb func OnGlobalReleaseInput(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_scrollDragging && (evt.IsAction(n"click") || evt.IsAction(n"mouse_left")) {
      this.m_scrollDragging = false;
      evt.Consume();
      evt.Handle();
      return true;
    };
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
    if Equals(key, EInputKey.IK_MouseWheelUp) { this.m_scrollDelta = -1; return; };
    if Equals(key, EInputKey.IK_MouseWheelDown) { this.m_scrollDelta = 1; return; };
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
      if this.m_scrollRequested {
        this.m_scrollRequested = false;
        this.ScrollTo(this.m_requestedRow);
      };
      if this.m_scrollDelta != 0 {
        this.ScrollTo(this.m_firstRow + this.m_scrollDelta);
        this.m_scrollDelta = 0;
        if this.m_input == 3 || this.m_input == 4 { this.m_input = 0; };
      };
      this.RefreshFocus();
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
    let start = this.m_firstRow * this.m_columns;
    if this.m_keyFocus < start || this.m_keyFocus >= start + this.m_pageSize { this.m_keyFocus = start; };
    if action == 5 {
      if !this.m_keyNav && this.m_lastHovered < 0 {
        if this.m_appliedIndex < start || this.m_appliedIndex >= start + this.m_pageSize {
          this.m_keyFocus = start;
          this.m_keyNav = true;
          this.RefreshFocus();
          return;
        };
        this.m_keyFocus = this.m_appliedIndex;
      };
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
    let focusRow = this.m_keyFocus / this.m_columns;
    if focusRow < this.m_firstRow {
      this.m_firstRow = focusRow;
      this.DrawRows();
    } else {
      if focusRow >= this.m_firstRow + this.m_rows {
        this.m_firstRow = focusRow - this.m_rows + 1;
        this.DrawRows();
      } else {
        this.RefreshFocus();
      };
    };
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
          index = this.m_firstRow * this.m_columns + i;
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
