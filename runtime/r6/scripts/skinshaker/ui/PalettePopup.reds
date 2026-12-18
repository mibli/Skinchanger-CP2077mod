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

  public static func Build(scopeMode: Bool) -> ref<SSPaletteCell> {
    let cell = new SSPaletteCell();
    cell.CreateInstance();
    cell.Configure(scopeMode);
    return cell;
  }

  protected func CreateWidgets() {
    super.CreateWidgets();

    this.m_icon = new inkImage();
    this.m_icon.SetName(n"SSFinishThumbnail");
    this.m_icon.SetFitToContent(false);
    this.m_icon.SetAnchor(inkEAnchor.TopCenter);
    this.m_icon.SetAnchorPoint(Vector2(0.5, 0.0));
    this.m_icon.SetMargin(inkMargin(0.0, 8.0, 0.0, 0.0));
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

  private func Configure(scopeMode: Bool) -> Void {
    this.m_root.SetSize(Vector2(340.0, scopeMode ? 236.0 : 180.0));
    this.m_icon.SetSize(scopeMode ? Vector2(260.0, 180.0) : Vector2(320.0, 124.0));
    this.m_label.SetFitToContent(false);
    this.m_label.SetFontSize(28);
    this.m_label.SetSize(Vector2(312.0, 40.0));
    this.m_label.SetAnchor(inkEAnchor.BottomCenter);
    this.m_label.SetAnchorPoint(Vector2(0.5, 1.0));
    this.m_label.SetMargin(inkMargin(0.0, 0.0, 0.0, 5.0));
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

public class SSPalettePopup extends InMenuPopup {
  private let m_command: ref<SSPaletteCommand>;
  private let m_options: array<ref<SSVariantOption>>;
  private let m_buttons: array<ref<SSPaletteCell>>;
  private let m_content: ref<InMenuPopupContent>;
  private let m_pageLabel: ref<inkText>;
  private let m_prev: ref<SimpleButton>;
  private let m_next: ref<SimpleButton>;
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

  public func Setup(command: ref<SSPaletteCommand>, options: array<ref<SSVariantOption>>) -> Void {
    this.m_command = command;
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
    this.m_page = this.m_keyFocus / 9;
  }

  protected cb func OnCreate() {
    super.OnCreate();
    if IsDefined(this.m_container) {
      this.m_container.SetAnchor(inkEAnchor.Centered);
      this.m_container.SetAnchorPoint(Vector2(0.5, 0.5));
      this.m_container.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
    };
    this.m_content = InMenuPopupContent.Create();
    this.m_content.SetTitle(this.m_command.isScope ? "Scope appearance" : "Weapon appearance");
    this.m_content.Reparent(this);
    let panel = this.m_content.GetContainerWidget();
    panel.SetFitToContent(true);
    let row: ref<inkHorizontalPanel>;
    let cell: ref<SSPaletteCell>;
    let button: ref<SimpleButton>;
    let i: Int32 = 0;
    while i < 9 {
      if i % 3 == 0 {
        row = new inkHorizontalPanel();
        row.SetFitToContent(true);
        row.SetChildMargin(inkMargin(0.0, 0.0, 14.0, 12.0));
        row.Reparent(panel);
      };
      cell = SSPaletteCell.Build(this.m_command.isScope);
      cell.GetRootWidget().SetAffectsLayoutWhenHidden(true);
      cell.RegisterToCallback(n"OnBtnClick", this, n"OnSSChoose");
      cell.Reparent(row, this.GetGameController());
      ArrayPush(this.m_buttons, cell);
      i += 1;
    };
    row = new inkHorizontalPanel();
    row.SetFitToContent(true);
    row.SetChildMargin(inkMargin(0.0, 12.0, 14.0, 0.0));
    row.Reparent(panel);
    this.m_prev = SimpleButton.Create();
    this.m_prev.SetText("Previous");
    this.m_prev.SetWidth(220.0);
    this.m_prev.RegisterToCallback(n"OnBtnClick", this, n"OnSSPrev");
    this.m_prev.Reparent(row, this.GetGameController());
    this.m_pageLabel = new inkText();
    this.m_pageLabel.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageLabel.SetFontStyle(n"Medium");
    this.m_pageLabel.SetFontSize(32);
    this.m_pageLabel.SetFitToContent(true);
    this.m_pageLabel.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageLabel.Reparent(row);
    this.m_next = SimpleButton.Create();
    this.m_next.SetText("Next");
    this.m_next.SetWidth(220.0);
    this.m_next.RegisterToCallback(n"OnBtnClick", this, n"OnSSNext");
    this.m_next.Reparent(row, this.GetGameController());
    button = SimpleButton.Create();
    button.SetText("Close");
    button.SetWidth(220.0);
    button.RegisterToCallback(n"OnBtnClick", this, n"OnSSClose");
    button.Reparent(row, this.GetGameController());
    this.DrawPage();
  }

  private func DrawPage() -> Void {
    let i: Int32 = 0;
    let index: Int32;
    let id: TweakDBID;
    let current: Bool;
    let option: ref<SSVariantOption>;
    while i < ArraySize(this.m_buttons) {
      index = this.m_page * 9 + i;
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
    this.m_pageLabel.SetText(ToString(this.m_page + 1) + " / " + ToString((ArraySize(this.m_options) + 8) / 9));
    this.m_prev.GetRootWidget().SetVisible(this.m_page > 0);
    this.m_next.GetRootWidget().SetVisible((this.m_page + 1) * 9 < ArraySize(this.m_options));
  }

  // Register only while this popup exists, before native inventory dispatch.
  // Never construct, destroy or redraw widgets in the input callbacks.
  protected cb func OnAttach() {
    super.OnAttach();
    if !this.m_captureRegistered {
      this.RegisterToGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPrePress");
      this.RegisterToGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPreRelease");
      this.RegisterToGlobalInputCallback(n"OnPreOnHold", this, n"OnSSPrePress");
      this.RegisterToGlobalInputCallback(n"OnPreOnRepeat", this, n"OnSSPrePress");
      this.m_captureRegistered = true;
    };
  }

  private func UnregisterCapture() -> Void {
    if !this.m_captureRegistered { return; };
    this.m_captureRegistered = false;
    if IsDefined(this.GetGameController()) {
      this.UnregisterFromGlobalInputCallback(n"OnPreOnPress", this, n"OnSSPrePress");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnRelease", this, n"OnSSPreRelease");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnHold", this, n"OnSSPrePress");
      this.UnregisterFromGlobalInputCallback(n"OnPreOnRepeat", this, n"OnSSPrePress");
    };
  }

  private func InputAction(evt: ref<inkPointerEvent>) -> Int32 {
    if !IsDefined(evt) || evt.IsAction(n"click") || evt.IsAction(n"mouse_left") { return 0; };
    let direction = SSPaletteInput.Direction(evt);
    if direction > 0 { return direction; };
    if evt.IsAction(n"proceed") || evt.IsAction(n"select") { return 5; };
    return 0;
  }

  private func Capture(evt: ref<inkPointerEvent>, release: Bool) -> Bool {
    if this.m_invalidated || (!this.m_closing && !this.IsTopPopup()) { return false; };
    let action = this.InputAction(evt);
    if action == 0 { return false; };
    if release && !this.m_closing && !evt.IsConsumed() { this.m_input = action; };
    evt.Consume();
    evt.Handle();
    let service = SSPaletteService.Get();
    if IsDefined(service) { service.RecordConsumed(); };
    return true;
  }

  protected cb func OnSSPrePress(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, false); }
  protected cb func OnSSPreRelease(evt: ref<inkPointerEvent>) -> Bool { return this.Capture(evt, true); }

  protected cb func OnGlobalReleaseInput(evt: ref<inkPointerEvent>) -> Bool {
    if this.Capture(evt, true) { return true; };
    return super.OnGlobalReleaseInput(evt);
  }

  public func QueueRawKey(key: EInputKey) -> Void {
    if this.m_closing || this.m_invalidated || !this.IsTopPopup() { return; };
    if Equals(key, EInputKey.IK_Left) { this.m_input = 1; };
    if Equals(key, EInputKey.IK_Right) { this.m_input = 2; };
    if Equals(key, EInputKey.IK_Up) { this.m_input = 3; };
    if Equals(key, EInputKey.IK_Down) { this.m_input = 4; };
    if Equals(key, EInputKey.IK_Enter) { this.m_input = 5; };
  }

  public func TickInput() -> Void {
    let action = this.m_input;
    this.m_input = 0;
    if action == 0 || this.m_closing || this.m_invalidated || !this.IsTopPopup() { return; };
    let count = ArraySize(this.m_options);
    if count <= 0 { return; };
    if this.m_keyFocus / 9 != this.m_page { this.m_keyFocus = this.m_page * 9; };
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
    if action == 3 { this.m_keyFocus -= 3; };
    if action == 4 { this.m_keyFocus += 3; };
    if this.m_keyFocus < 0 { this.m_keyFocus = 0; };
    if this.m_keyFocus >= count { this.m_keyFocus = count - 1; };
    this.m_keyNav = true;
    if this.m_keyFocus / 9 != this.m_page {
      this.m_page = this.m_keyFocus / 9;
      this.DrawPage();
    } else {
      let i = 0;
      while i < ArraySize(this.m_buttons) {
        this.m_buttons[i].SetKeyFocus(this.m_page * 9 + i == this.m_keyFocus);
        i += 1;
      };
    };
  }

  protected cb func OnSSPrev(widget: wref<inkWidget>) {
    if !this.m_closing && this.m_page > 0 { this.m_page -= 1; this.m_keyNav = false; this.DrawPage(); };
  }
  protected cb func OnSSNext(widget: wref<inkWidget>) {
    if !this.m_closing && (this.m_page + 1) * 9 < ArraySize(this.m_options) { this.m_page += 1; this.m_keyNav = false; this.DrawPage(); };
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
          index = this.m_page * 9 + i;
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
    this.Close();
  }

  public func Close() {
    if this.m_closing { return; };
    this.m_closing = true;
    super.Close();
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
