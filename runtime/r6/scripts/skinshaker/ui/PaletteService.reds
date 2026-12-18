import Codeware.UI.*

// The menu passes actual ItemIDs, never a slot index or a record-name guess.
public class SSPaletteCommand extends IScriptable {
  public let weapon: ItemID;
  public let scope: ItemID;
  public let isScope: Bool;
  public let target: String;
}

public class SSHiddenHintState extends IScriptable {
  public let widget: wref<inkWidget>;
  public let visible: Bool;
  public let layout: Bool;
}

public class SSPaletteCacheEntry extends IScriptable {
  public let owner: wref<InventoryWeaponItemChooser>;
  public let scope: Bool;
  public let view: ref<SSPalettePopup>;
}

public class SSPaletteService extends ScriptableService {
  private let m_ready: Bool;
  private let m_shapeAttempted: Bool;
  private let m_shapeToken: ref<ResourceToken>;
  private let m_pending: ref<SSPaletteCommand>;
  private let m_popup: wref<SSPalettePopup>;
  private let m_cache: array<ref<SSPaletteCacheEntry>>;
  private let m_reopen: wref<SSPalettePopup>;
  private let m_reopenAge: Float;
  private let m_closeReleaseGuard: Float;
  private let m_cacheBuilt: Int32;
  private let m_cacheHits: Int32;
  private let m_warmRetry: Float;
  private let m_screenHost: wref<gameuiInventoryGameController>;
  private let m_layoutReady: Bool;
  private let m_layoutAge: Float;
  private let m_layoutNext: Float;
  private let m_layoutRetries: Int32;
  private let m_rawRegistered: Bool;
  private let m_rawKey: EInputKey;
  private let m_navGuard: Float;
  private let m_hiddenHints: wref<inkWidget>;
  private let m_hintsWereVisible: Bool;
  private let m_pickerHintRow: wref<inkWidget>;
  private let m_pickerHintHolder: wref<inkCompoundWidget>;
  private let m_hiddenHintRows: array<ref<SSHiddenHintState>>;
  private let m_hostConsumed: Int32;
  private let m_geometryDiagnostic: String;
  private let m_hintRow: wref<inkWidget>;
  private let m_hintController: wref<ButtonHints>;
  private let m_hintRetry: Float;
  private let m_hintDiagnostic: String;
  private let m_hintFailed: wref<ButtonHints>;
  private let m_consumed: Int32;
  private let m_hoveredTile: wref<inkWidget>;
  private let m_inputDiagnostic: String;
  private let m_update: wref<InventoryItemModeLogicController>;
  private let m_openOwner: wref<InventoryWeaponItemChooser>;
  private let m_openCommand: ref<SSPaletteCommand>;
  private let m_overlay: ref<inkCanvas>;
  private let m_right: wref<InventoryWeaponItemChooser>;
  private let m_left: wref<InventoryWeaponItemChooser>;
  private let m_removeOverlay: Bool;
  private let m_primaryDiagnostic: String;
  private let m_secondaryDiagnostic: String;

  public static func Get() -> ref<SSPaletteService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SSPaletteService") as SSPaletteService;
  }

  public func SetReady(ready: Bool) -> Void {
    this.m_ready = ready;
    if ready && !this.m_shapeAttempted {
      this.m_shapeAttempted = true;
      this.m_shapeToken = SSPaletteShapes.Prepare();
    };
    if !ready { this.m_pending = null; this.CancelUI(); };
    if ready && !this.m_rawRegistered {
      let callbacks = GameInstance.GetCallbackSystem();
      if IsDefined(callbacks) {
        callbacks.RegisterCallback(n"Input/Key", this, n"OnSSRawKey")
          .AddTarget(InputTarget.Key(EInputKey.IK_V))
          .AddTarget(InputTarget.Key(EInputKey.IK_Left))
          .AddTarget(InputTarget.Key(EInputKey.IK_Right))
          .AddTarget(InputTarget.Key(EInputKey.IK_Up))
          .AddTarget(InputTarget.Key(EInputKey.IK_Down))
          .AddTarget(InputTarget.Key(EInputKey.IK_Enter))
          .AddTarget(InputTarget.Key(EInputKey.IK_C))
          .AddTarget(InputTarget.Key(EInputKey.IK_Escape))
          .AddTarget(InputTarget.Key(EInputKey.IK_MouseWheelUp))
          .AddTarget(InputTarget.Key(EInputKey.IK_MouseWheelDown));
        this.m_rawRegistered = true;
        this.m_inputDiagnostic = "V ready";
      };
    };
  }

  public func ShapeResourceReady() -> Bool {
    return IsDefined(this.m_shapeToken) && this.m_shapeToken.IsLoaded();
  }

  public func ShapeStatus() -> String {
    if !this.m_shapeAttempted { return "not requested"; };
    if !IsDefined(this.m_shapeToken) { return "creation/load request failed"; };
    if this.m_shapeToken.IsFailed() { return "resource load failed"; };
    if this.m_shapeToken.IsLoaded() { return "named presets ready"; };
    return "loading";
  }

  public func IsReady() -> Bool { return this.m_ready; }
  public func CanOpen() -> Bool { return this.m_ready && !IsDefined(this.m_popup) && !IsDefined(this.m_pending) && !IsDefined(this.m_openCommand); }
  public func FindCached(owner: wref<InventoryWeaponItemChooser>, command: ref<SSPaletteCommand>) -> ref<SSPalettePopup> {
    let i = 0;
    while i < ArraySize(this.m_cache) {
      let entry = this.m_cache[i];
      let view: wref<SSPalettePopup> = entry.view;
      if Equals(entry.owner, owner) && Equals(entry.scope, command.isScope) {
        if entry.view.Matches(command) { return entry.view; };
        if Equals(view, this.m_popup) { return null; };
        entry.view.Dispose();
        ArrayErase(this.m_cache, i);
        return null;
      };
      i += 1;
    };
    return null;
  }

  public func Cache(owner: wref<InventoryWeaponItemChooser>, command: ref<SSPaletteCommand>, view: ref<SSPalettePopup>) -> Bool {
    if ArraySize(this.m_cache) >= 4 || !IsDefined(view) || !IsDefined(this.m_screenHost) { return false; };
    let entry = new SSPaletteCacheEntry();
    entry.owner = owner;
    entry.scope = command.isScope;
    entry.view = view;
    ArrayPush(this.m_cache, entry);
    this.m_cacheBuilt += 1;
    return true;
  }

  public func SetPopup(popup: ref<SSPalettePopup>) -> Void {
    if !this.CanOpen() || !IsDefined(popup) { return; };
    this.m_popup = popup;
    this.m_cacheHits += 1;
    popup.ShowCached();
  }

  private func ClearCache() -> Void {
    this.m_popup = null;
    this.m_reopen = null;
    this.m_navGuard = 0.0;
    this.m_closeReleaseGuard = 0.0;
    let entry: ref<SSPaletteCacheEntry>;
    for entry in this.m_cache { entry.view.Dispose(); };
    ArrayClear(this.m_cache);
  }

  public func RecordConsumed() -> Void { this.m_consumed += 1; }

  public func BlockInventoryNavigation(host: wref<gameuiInventoryGameController>, evt: ref<inkPointerEvent>) -> Bool {
    if !this.IsScreenHost(host) || !IsDefined(evt) { return false; };
    let directional = SSPaletteInput.Direction(evt) > 0;
    let closing = SSPaletteInput.ConfirmCancel(evt);
    if IsDefined(this.m_popup) { return directional || closing || SSPaletteInput.Wheel(evt) != 0; };
    return (this.m_navGuard > 0.0 && directional) || (this.m_closeReleaseGuard > 0.0 && closing);
  }

  public func GuardHostInput(host: wref<gameuiInventoryGameController>, evt: ref<inkPointerEvent>, phase: Int32) -> Bool {
    if !IsDefined(evt) || !this.IsScreenHost(host) { return false; };
    if IsDefined(this.m_popup) {
      let captured = this.m_popup.Capture(evt, phase);
      if captured { this.m_hostConsumed += 1; };
      return captured;
    };
    // Fresh input always wins. Only releases/repeats of the recently closed
    // interaction can be intercepted and only for a bounded time.
    if phase == 1 {
      if SSPaletteInput.Direction(evt) > 0 { this.m_navGuard = 0.0; };
      if SSPaletteInput.ConfirmCancel(evt) { this.m_closeReleaseGuard = 0.0; };
      return false;
    };
    if !this.BlockInventoryNavigation(host, evt) { return false; };
    evt.Consume();
    evt.Handle();
    this.m_hostConsumed += 1;
    return true;
  }

  public func ClearPopup(popup: wref<SSPalettePopup>) -> Void {
    if !Equals(this.m_popup, popup) { return; };
    if popup.WantsReopen() { this.m_reopen = popup; this.m_reopenAge = 0.0; };
    this.m_popup = null;
    this.m_navGuard = 0.20;
    this.m_closeReleaseGuard = 0.20;
    this.RestoreHints();
  }

  public func SetDiagnostics(secondary: Bool, status: String) -> Void {
    if secondary { this.m_secondaryDiagnostic = status; } else { this.m_primaryDiagnostic = status; };
  }

  public func Diagnostics() -> String {
    let warm = 0;
    let entry: ref<SSPaletteCacheEntry>;
    for entry in this.m_cache { if entry.view.IsWarmed() { warm += 1; }; };
    let primary = this.m_primaryDiagnostic;
    let secondary = this.m_secondaryDiagnostic;
    if IsDefined(this.m_right) { primary += this.m_right.SSTabStatus(); };
    if IsDefined(this.m_left) { secondary += this.m_left.SSTabStatus(); };
    return "Primary: " + primary + "\nSecondary: " + secondary + "\nInput: " + this.m_inputDiagnostic + " | hint: " + this.m_hintDiagnostic + " | consumed: " + ToString(this.m_consumed) + " | host guard: " + ToString(this.m_hostConsumed) + " | cache: " + ToString(ArraySize(this.m_cache)) + " warmed: " + ToString(warm) + " built: " + ToString(this.m_cacheBuilt) + " opens: " + ToString(this.m_cacheHits) + " active: " + ToString(IsDefined(this.m_popup)) + "\nGeometry: " + this.m_geometryDiagnostic + "\nShapes: " + this.ShapeStatus();
  }

  public func TextureDiagnostics() -> String {
    let report = "";
    if IsDefined(this.m_right) { report += "Primary " + this.m_right.SSTextureReport(); };
    if IsDefined(this.m_left) { report += "\nSecondary " + this.m_left.SSTextureReport(); };
    return StrLen(report) > 0 ? report : "Open an equipped weapon's detail screen first.";
  }

  public func HoverTile(host: wref<gameuiInventoryGameController>, tile: wref<inkWidget>) -> Void {
    if this.IsScreenHost(host) { this.m_hoveredTile = tile; };
  }

  public func SetGeometryDiagnostic(message: String) -> Void { this.m_geometryDiagnostic = message; }
  private cb func OnSSRawKey(evt: ref<KeyInputEvent>) {
    if !this.m_ready || !IsDefined(this.m_screenHost) || !IsDefined(evt) { return; };
    if !Equals(evt.GetAction(), EInputAction.IACT_Press) || evt.IsShiftDown() || evt.IsControlDown() || evt.IsAltDown() { return; };
    let key = evt.GetKey();
    if IsDefined(this.m_popup) || Equals(key, EInputKey.IK_V) { this.m_rawKey = key; };
  }

  private func RemoveHint() -> Void {
    if IsDefined(this.m_hintRow) {
      let parent = this.m_hintRow.GetParentWidget() as inkCompoundWidget;
      if IsDefined(parent) { parent.RemoveChild(this.m_hintRow); };
    };
    this.m_hintRow = null;
    this.m_hintController = null;
  }

  private func RestoreHints() -> Void {
    if IsDefined(this.m_pickerHintRow) {
      let parent = this.m_pickerHintRow.GetParentWidget() as inkCompoundWidget;
      if IsDefined(parent) { parent.RemoveChild(this.m_pickerHintRow); };
    };
    this.m_pickerHintRow = null;
    this.m_pickerHintHolder = null;
    let state: ref<SSHiddenHintState>;
    for state in this.m_hiddenHintRows {
      if IsDefined(state.widget) {
        state.widget.SetAffectsLayoutWhenHidden(state.layout);
        state.widget.SetVisible(state.visible);
      };
    };
    ArrayClear(this.m_hiddenHintRows);
    if IsDefined(this.m_hiddenHints) { this.m_hiddenHints.SetVisible(this.m_hintsWereVisible); };
    this.m_hiddenHints = null;
  }

  private func UpdatePickerHints(active: wref<InventoryItemModeLogicController>) -> Void {
    this.RemoveHint();
    if !IsDefined(active) { this.RestoreHints(); return; };
    let hints = active.SSGetButtonHints();
    if !IsDefined(hints) { this.RestoreHints(); return; };
    let holder = hints.SSPickerHintHolder();
    let root = hints.GetRootWidget();
    if !IsDefined(holder) || !IsDefined(root) { this.RestoreHints(); return; };
    if !Equals(holder, this.m_pickerHintHolder) || !Equals(root, this.m_hiddenHints) || !IsDefined(this.m_pickerHintRow)
      || !Equals(this.m_pickerHintRow.GetParentWidget(), holder) {
      this.RestoreHints();
      this.m_hiddenHints = root;
      this.m_hintsWereVisible = root.IsVisible();
      this.m_pickerHintHolder = holder;
      this.m_pickerHintRow = hints.SSCreatePickerHints();
      if !IsDefined(this.m_pickerHintRow) { this.RestoreHints(); return; };
    };
    // Only the ordinary rows are hidden. Keep the actual native hint holder
    // and its own layout alive, rather than drawing into a different layer.
    root.SetVisible(true);
    let i = 0;
    let count = holder.GetNumChildren();
    while i < count && i < 64 {
      let widget = holder.GetWidget(i);
      if IsDefined(widget) && !Equals(widget, this.m_pickerHintRow) {
        let known = false;
        let saved: ref<SSHiddenHintState>;
        for saved in this.m_hiddenHintRows { if Equals(saved.widget, widget) { known = true; break; }; };
        if !known {
          let state = new SSHiddenHintState();
          state.widget = widget;
          state.visible = widget.IsVisible();
          state.layout = widget.GetAffectsLayoutWhenHidden();
          ArrayPush(this.m_hiddenHintRows, state);
        };
        widget.SetAffectsLayoutWhenHidden(false);
        widget.SetVisible(false);
      };
      i += 1;
    };
    this.m_pickerHintRow.SetVisible(true);
    this.m_hintDiagnostic = "picker keycaps in native holder; shown=" + ToString(SSPaletteUI.Visible(this.m_pickerHintRow));
  }

  private func UpdateHint(active: wref<InventoryItemModeLogicController>, step: Float) -> Void {
    if IsDefined(this.m_popup) {
      this.UpdatePickerHints(active);
      return;
    };
    this.RestoreHints();
    let rightMode: Int32;
    let leftMode: Int32;
    if this.CanOpen() && this.m_layoutReady {
      if IsDefined(this.m_right) { rightMode = this.m_right.SSTargetMode(this.m_hoveredTile); };
      if IsDefined(this.m_left) { leftMode = this.m_left.SSTargetMode(this.m_hoveredTile); };
    };
    let show = (rightMode > 0 && leftMode == 0) || (leftMode > 0 && rightMode == 0);
    if !show || !IsDefined(active) {
      this.RemoveHint();
      this.m_hintRetry = 0.0;
      this.m_hintDiagnostic = "hidden";
      return;
    };
    let hints = active.SSGetButtonHints();
    if !IsDefined(hints) {
      this.RemoveHint();
      this.m_hintDiagnostic = "native hints unavailable";
      return;
    };
    if Equals(this.m_hintFailed, hints) { this.m_hintDiagnostic = "native row not uniquely captured"; return; };
    if IsDefined(this.m_hintRow) && Equals(this.m_hintController, hints) && IsDefined(this.m_hintRow.GetParentWidget()) { return; };
    this.RemoveHint();
    if this.m_hintRetry > 0.0 { this.m_hintRetry -= step; return; };
    let row = hints.SSCreateAppearanceHint();
    if IsDefined(row) {
      this.m_hintRow = row;
      this.m_hintController = hints;
      this.m_hintDiagnostic = "V keycap row spawned";
      this.m_hintRetry = 0.10;
    } else {
      this.m_hintDiagnostic = "hint holder unavailable";
      this.m_hintFailed = hints;
    };
  }

  private func ProcessRawKey() -> Void {
    let key = this.m_rawKey;
    this.m_rawKey = EInputKey.IK_None;
    if Equals(key, EInputKey.IK_None) || !IsDefined(this.m_screenHost) { return; };
    if IsDefined(this.m_popup) {
      if Equals(key, EInputKey.IK_V) { this.m_popup.RequestReopen(); } else { this.m_popup.QueueRawKey(key); };
      return;
    };
    if !Equals(key, EInputKey.IK_V) { return; };
    if !this.CanOpen() { this.m_inputDiagnostic = "V received; palette busy"; return; };
    let rightMode: Int32;
    let leftMode: Int32;
    if IsDefined(this.m_right) { rightMode = this.m_right.SSTargetMode(this.m_hoveredTile); };
    if IsDefined(this.m_left) { leftMode = this.m_left.SSTargetMode(this.m_hoveredTile); };
    if rightMode > 0 && leftMode == 0 && this.m_right.SSRequestHotkey(rightMode) {
      this.m_inputDiagnostic = rightMode == 2 ? "V: primary scope" : "V: primary weapon";
    } else {
      if leftMode > 0 && rightMode == 0 && this.m_left.SSRequestHotkey(leftMode) {
        this.m_inputDiagnostic = leftMode == 2 ? "V: secondary scope" : "V: secondary weapon";
      } else {
        this.m_inputDiagnostic = "V received; no unique settled target";
      };
    };
  }

  public func IsScreenHost(host: wref<gameuiInventoryGameController>) -> Bool {
    return IsDefined(host) && Equals(host, this.m_screenHost);
  }

  public func EnterScreen(host: wref<gameuiInventoryGameController>) -> Void {
    if !IsDefined(host) { return; };
    if IsDefined(this.m_screenHost) && !Equals(host, this.m_screenHost) { this.CancelUI(); };
    this.m_screenHost = host;
    host.SSRegisterPaletteGuard();
    this.m_hostConsumed = 0;
    this.m_cacheBuilt = 0;
    this.m_cacheHits = 0;
    this.m_warmRetry = 0.0;
    this.m_hintFailed = null;
    this.m_consumed = 0;
    this.m_hoveredTile = null;
    this.m_rawKey = EInputKey.IK_None;
    this.m_closeReleaseGuard = 0.0;
    this.m_navGuard = 0.0;
    this.m_layoutReady = false;
    this.m_layoutAge = 0.0;
    this.m_layoutNext = 0.10;
    this.m_layoutRetries = 3;
    let selection = SSSelectionService.Get();
    if IsDefined(selection) { this.m_update = selection.GetItemModeController(); };
  }

  public func ScreenLayoutReady(host: wref<gameuiInventoryGameController>) -> Void {
    if !this.IsScreenHost(host) { return; };
    let selection = SSSelectionService.Get();
    if IsDefined(selection) { this.m_update = selection.GetItemModeController(); };
    this.m_layoutReady = true;
    // The animation callback is not a guarantee of valid geometry.
    // Retry catalogue discovery at spaced intervals, then track the
    // cached live tiles separately every tick.
    this.m_layoutAge = 0.0;
    this.m_layoutNext = 0.10;
    this.m_layoutRetries = 3;
  }

  public func LeaveScreen(host: wref<gameuiInventoryGameController>) -> Void {
    if !this.IsScreenHost(host) { return; };
    this.CancelUI();
  }

  public func RequestUpdate(controller: wref<InventoryItemModeLogicController>) -> Void {
    if IsDefined(this.m_screenHost) { this.m_update = controller; };
  }

  public func RequestOpen(owner: wref<InventoryWeaponItemChooser>, command: ref<SSPaletteCommand>) -> Bool {
    if !this.CanOpen() || !IsDefined(this.m_screenHost) || !IsDefined(owner) || !IsDefined(command) { return false; };
    this.m_openOwner = owner;
    this.m_openCommand = command;
    return true;
  }

  public func CancelUI() -> Void {
    this.m_screenHost = null;
    this.m_layoutReady = false;
    this.m_layoutRetries = 0;
    this.m_hoveredTile = null;
    this.m_rawKey = EInputKey.IK_None;
    this.m_closeReleaseGuard = 0.0;
    this.m_navGuard = 0.0;
    this.m_update = null;
    this.m_openOwner = null;
    this.m_openCommand = null;
    this.m_removeOverlay = true;
    // The overlay and its cached views are released on the next update.
    this.m_reopen = null;
    this.m_primaryDiagnostic = "Detail screen closed";
    this.m_secondaryDiagnostic = "Detail screen closed";
  }

  private func RemoveOverlay() -> Void {
    this.ClearCache();
    if IsDefined(this.m_overlay) {
      this.m_overlay.SetVisible(false);
      let parent = this.m_overlay.GetParentWidget() as inkCompoundWidget;
      if IsDefined(parent) { parent.RemoveChild(this.m_overlay); };
      this.m_overlay = null;
    };
    this.m_right = null;
    this.m_left = null;
    this.m_removeOverlay = false;
  }

  public func EnsureOverlay(host: wref<gameuiInventoryGameController>, right: wref<InventoryWeaponItemChooser>, left: wref<InventoryWeaponItemChooser>) -> wref<inkCompoundWidget> {
    let root = host.GetRootCompoundWidget();
    if !IsDefined(root) || !this.IsScreenHost(host) || !this.m_ready || (!IsDefined(right) && !IsDefined(left)) {
      this.RemoveOverlay();
      return null;
    };
    if IsDefined(this.m_overlay) && (!Equals(this.m_overlay.GetParentWidget(), root) || !Equals(this.m_right, right) || !Equals(this.m_left, left)) {
      this.RemoveOverlay();
    };
    if !IsDefined(this.m_overlay) {
      this.m_overlay = new inkCanvas();
      this.m_overlay.SetName(n"SSInventoryOverlay");
      this.m_overlay.SetAnchor(inkEAnchor.Fill);
      this.m_overlay.SetInteractive(false);
      this.m_overlay.SetAffectsLayoutWhenHidden(false);
      this.m_overlay.Reparent(root);
      this.m_right = right;
      this.m_left = left;
    };
    this.m_overlay.SetVisible(true);
    return this.m_overlay;
  }

  public func Queue(command: ref<SSPaletteCommand>) -> Bool {
    if !this.m_ready || !IsDefined(command) || IsDefined(this.m_pending) { return false; };
    this.m_pending = command;
    return true;
  }

  public func Refresh(command: ref<SSPaletteCommand>) -> Void {
    let host = SSSelectionService.Get();
    if IsDefined(host) {
      let controller = host.GetItemModeController();
      if IsDefined(controller) { controller.SSRefreshPaletteItem(command); };
    };
  }

  public func Take(dt: Float) -> ref<SSPaletteCommand> {
    let step = dt;
    if step <= 0.0 { step = 0.016; };
    if step > 0.05 { step = 0.05; };
    if this.m_navGuard > 0.0 { this.m_navGuard -= step; };
    if this.m_closeReleaseGuard > 0.0 { this.m_closeReleaseGuard -= step; };
    if this.m_removeOverlay {
      this.RemoveHint();
      this.RestoreHints();
      this.RemoveOverlay();
      this.m_hintRetry = 0.0;
    };
    let selection = SSSelectionService.Get();
    let active: wref<InventoryItemModeLogicController>;
    if IsDefined(selection) { active = selection.GetItemModeController(); };
    let update = this.m_update;
    this.m_update = null;
    if IsDefined(this.m_screenHost) {
      this.m_layoutAge += step;
      if this.m_layoutRetries > 0 && this.m_layoutAge >= this.m_layoutNext {
        this.m_layoutRetries -= 1;
        this.m_layoutNext += 0.25;
        update = active;
      };
      // Fallback for screen variants whose fade-complete callback does not
      // run. The same geometry settling gate still applies.
      if !this.m_layoutReady && this.m_layoutAge >= 0.65 { this.m_layoutReady = true; update = active; };
      if IsDefined(update) && Equals(active, update) { update.SSRunPaletteUpdate(); };
      if IsDefined(this.m_right) { this.m_right.SSTrackPalettes(step, this.m_layoutReady); };
      if IsDefined(this.m_left) { this.m_left.SSTrackPalettes(step, this.m_layoutReady); };
      if IsDefined(this.m_reopen) && !IsDefined(this.m_popup) {
        let reopen = this.m_reopen;
        this.m_reopenAge += step;
        let entry: ref<SSPaletteCacheEntry>;
        for entry in this.m_cache {
          let view: wref<SSPalettePopup> = entry.view;
          if Equals(view, reopen) && IsDefined(entry.owner) && SSPaletteItems.Equipped(reopen.Command().weapon) {
            entry.owner.SSOpenPalette(reopen.Command());
            break;
          };
        };
        if IsDefined(this.m_popup) || this.m_reopenAge >= 0.65 { this.m_reopen = null; };
      };
      this.m_warmRetry -= step;
      if this.m_layoutReady && !IsDefined(this.m_popup) && this.m_warmRetry <= 0.0 {
        this.m_warmRetry = 0.10;
        if IsDefined(this.m_right) { this.m_right.SSWarmPalettes(); };
        if IsDefined(this.m_left) { this.m_left.SSWarmPalettes(); };
      };
      // Prioritize an early-opened view; warm only one other view per tick.
      if IsDefined(this.m_popup) { this.m_popup.TickWarm(step); };
      let entry: ref<SSPaletteCacheEntry>;
      for entry in this.m_cache {
        let view: wref<SSPalettePopup> = entry.view;
        if !Equals(view, this.m_popup) && !entry.view.IsWarmed() { entry.view.TickWarm(step); break; };
      };
      this.ProcessRawKey();
      if IsDefined(this.m_popup) { this.m_popup.TickInput(step); };
      this.UpdateHint(active, step);
    };
    let owner = this.m_openOwner;
    let openCommand = this.m_openCommand;
    this.m_openOwner = null;
    this.m_openCommand = null;
    if IsDefined(this.m_screenHost) && IsDefined(active) && IsDefined(owner) && (Equals(owner, this.m_right) || Equals(owner, this.m_left)) && IsDefined(openCommand) {
      owner.SSOpenPalette(openCommand);
    };
    let command = this.m_pending;
    this.m_pending = null;
    return command;
  }
}

public abstract class SSPaletteItems {
  public static func ValidCount(count: Int32, scopeMode: Bool) -> Bool {
    return count > 0 && count <= (scopeMode ? 11 : 128);
  }

  public static func Equipped(id: ItemID) -> Bool {
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !ItemID.IsValid(id) { return false; };
    let data = EquipmentSystem.GetData(player);
    return IsDefined(data) && data.IsEquipped(id);
  }

  public static func WeaponOptions(id: ItemID) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    if !SSPaletteItems.Equipped(id) { return result; };
    let base = SSRecordNames.Of(ItemID.GetTDBID(id));
    result = SSInventoryVariants.GetVariants(base);
    if ArraySize(result) == 0 { result = SSInventoryVariants.GetIconicVariants(base); };
    return result;
  }

  // Read the live attachment through the actual slot data; never use the
  // hovered tile or a same-model substitute. Ambiguous results are rejected.
  public static func Scope(data: InventoryItemData) -> ItemID {
    let empty: ItemID;
    let result: ItemID;
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !SSPaletteItems.Equipped(data.ID) { return empty; };
    let ts = GameInstance.GetTransactionSystem(GetGameInstance());
    if !IsDefined(ts) { return empty; };
    let weapon = ts.GetItemData(player, data.ID);
    if !IsDefined(weapon) { return empty; };
    let part: InnerItemData;
    let id: ItemID;
    let slot: TweakDBID;
    let attachments = InventoryItemData.GetAttachments(data);
    let count = ArraySize(attachments);
    if count < 0 || count > 128 { return empty; };
    for attachment in attachments {
      if IsDefined(attachment) {
        slot = attachment.SlotID;
        if StrContains(StrLower(TDBID.ToStringDEBUG(slot)), "scope") && weapon.HasPartInSlot(slot) {
          weapon.GetItemPart(part, slot);
          id = InnerItemData.GetItemID(part);
          if ItemID.IsValid(id) && StrBeginsWith(SSRecordNames.Of(ItemID.GetTDBID(id)), "Items.w_att_scope_") {
            if ItemID.IsValid(result) { return empty; };
            result = id;
          };
        };
      };
    };
    return result;
  }

  public static func ScopeOptions(id: ItemID) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    if ItemID.IsValid(id) {
      result = SSInventoryVariants.GetScopeVariants(SSRecordNames.Of(ItemID.GetTDBID(id)));
    };
    return result;
  }
}

