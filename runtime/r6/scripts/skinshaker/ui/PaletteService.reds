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

public class SSPaletteChromeEntry extends IScriptable {
  public let canvas: ref<inkCanvas>;
  public let width: Float;
  public let height: Float;
}

public class SSPaletteService extends ScriptableService {
  private let m_ready: Bool;
  private let m_shapeAttempted: Bool;
  private let m_shapeToken: ref<ResourceToken>;
  private let m_pending: ref<SSPaletteCommand>;
  private let m_popup: wref<SSPalettePopup>;
  private let m_popupOwner: wref<InventoryWeaponItemChooser>;
  private let m_popupCommand: ref<SSPaletteCommand>;
  private let m_reopenRequested: Bool;
  private let m_reopenOwner: wref<InventoryWeaponItemChooser>;
  private let m_reopenCommand: ref<SSPaletteCommand>;
  private let m_reopenAge: Float;
  private let m_chromeCache: array<ref<SSPaletteChromeEntry>>;
  private let m_chromeHits: Int32;
  private let m_releaseGuardHits: Int32;
  private let m_postGuardHits: Int32;
  private let m_confirmGuard: Float;
  private let m_openCooldown: Float;
  private let m_nativeNotifications: wref<inkCompoundWidget>;
  private let m_lastNativeParent: wref<inkWidget>;
  private let m_lastNativeWrapper: wref<inkWidget>;
  private let m_nativeBaseline: Int32;
  private let m_nativeObserved: Bool;
  private let m_nativeReadyAge: Float;
  private let m_nativeWasReady: Bool;
  private let m_openWaitAge: Float;
  private let m_trace: array<String>;
  private let m_traceTime: Float;
  private let m_modalSequence: Int32;
  private let m_orphan: ref<SSPalettePopup>;
  private let m_screenHost: wref<gameuiInventoryGameController>;
  private let m_layoutReady: Bool;
  private let m_layoutAge: Float;
  private let m_layoutNext: Float;
  private let m_layoutRetries: Int32;
  private let m_rawRegistered: Bool;
  private let m_rawKey: EInputKey;
  private let m_padOpenGuard: Float;
  private let m_closeHeldKey: EInputKey;
  private let m_heldDirections: array<EInputKey>;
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
  private let m_hintKey: EInputKey;
  private let m_hintRetry: Float;
  private let m_hintDiagnostic: String;
  private let m_consumed: Int32;
  private let m_hoveredTile: wref<inkWidget>;
  private let m_focusOwner: wref<InventoryWeaponItemChooser>;
  private let m_focusMode: Int32;
  private let m_focusItem: ItemID;
  private let m_lastTabOwner: wref<InventoryWeaponItemChooser>;
  private let m_lastTabMode: Int32;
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
          .AddTarget(InputTarget.Key(EInputKey.IK_Pad_RightThumb))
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
        this.m_inputDiagnostic = "V / R3 ready";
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
  public func CanOpen() -> Bool { return this.m_ready && this.m_openCooldown <= 0.0 && !IsDefined(this.m_popup) && !IsDefined(this.m_pending) && !IsDefined(this.m_openCommand); }
  // Observe the actual native host supplied by Codeware to our popup.
  // The first open must not depend on a private reflection probe.
  public func ObserveNativeLayer(host: wref<inkGameController>, root: wref<inkWidget>) -> Void {
    if !IsDefined(host) || !IsDefined(root) { return; };
    let notifications: wref<inkCompoundWidget> = host.GetChildWidgetByPath(n"NotificationsContainer") as inkCompoundWidget;
    let wrapper = root.GetParentWidget();
    let parent: wref<inkWidget>;
    if IsDefined(wrapper) { parent = wrapper.GetParentWidget(); };
    if !IsDefined(notifications) && IsDefined(parent) { notifications = parent.GetParentWidget() as inkCompoundWidget; };
    if !IsDefined(notifications) { this.TraceModal("native layer not observable at attach"); return; };
    if !this.m_nativeObserved || !Equals(this.m_nativeNotifications, notifications) {
      this.m_nativeBaseline = notifications.GetNumChildren() - 1;
      if this.m_nativeBaseline < 0 { this.m_nativeBaseline = 0; };
    };
    this.m_nativeNotifications = notifications;
    this.m_lastNativeParent = parent;
    this.m_lastNativeWrapper = wrapper;
    this.m_nativeObserved = true;
    this.TraceModal("observed native notification layer");
  }

  private func OldNativeParentPresent() -> Bool {
    if !IsDefined(this.m_nativeNotifications) || !IsDefined(this.m_lastNativeParent) { return false; };
    let i = 0;
    while i < this.m_nativeNotifications.GetNumChildren() && i < 32 {
      let child = this.m_nativeNotifications.GetWidget(i);
      if Equals(child, this.m_lastNativeParent) { return true; };
      i += 1;
    };
    return false;
  }

  private func NativeLayerReady() -> Bool {
    let manager = CustomPopupManager.GetInstance();
    if !IsDefined(manager) || !manager.IsInitialized() { return false; };
    if !IsDefined(this.m_nativeNotifications) { return true; };
    if this.OldNativeParentPresent() { return false; };
    return this.m_nativeNotifications.GetNumChildren() <= this.m_nativeBaseline;
  }

  public func NativeOwnTokenMayRemain() -> Bool {
    // Never touch any foreign modal. Only the orphan's own token is eligible,
    // and only if a native notification child remains beyond the baseline.
    return IsDefined(this.m_orphan) && IsDefined(this.m_nativeNotifications) && this.m_nativeNotifications.GetNumChildren() > this.m_nativeBaseline;
  }

  private func NativeState() -> String {
    if !IsDefined(this.m_nativeNotifications) { return "native layer not yet observed (first open allowed)"; };
    let count = this.m_nativeNotifications.GetNumChildren();
    let report = "native children=" + ToString(count) + " baseline=" + ToString(this.m_nativeBaseline);
    report += " | old parent listed=" + ToString(this.OldNativeParentPresent());
    report += " | old wrapper attached=" + ToString(IsDefined(this.m_lastNativeWrapper) && IsDefined(this.m_lastNativeWrapper.GetParentWidget()));
    let i = 0;
    while i < count && i < 8 {
      let widget = this.m_nativeNotifications.GetWidget(i);
      if IsDefined(widget) {
        report += " [" + NameToString(widget.GetName()) + " visible=" + ToString(widget.IsVisible()) + " opacity=" + ToString(widget.GetOpacity());
        let compound = widget as inkCompoundWidget;
        if IsDefined(compound) {
          let j = 0;
          while j < compound.GetNumChildren() && j < 8 {
            let child = compound.GetWidget(j);
            if IsDefined(child) { report += " / " + NameToString(child.GetName()) + " visible=" + ToString(child.IsVisible()) + " opacity=" + ToString(child.GetOpacity()); };
            j += 1;
          };
        };
        report += "]";
      };
      i += 1;
    };
    return report;
  }

  public func TraceModal(message: String) -> Void {
    if ArraySize(this.m_trace) >= 48 { ArrayErase(this.m_trace, 0); };
    ArrayPush(this.m_trace, ToString(this.m_traceTime) + " #" + ToString(this.m_modalSequence) + " " + message);
  }

  public func ModalTrace() -> String {
    let report = "Modal=" + ToString(IsDefined(this.m_popup)) + " | orphan=" + ToString(IsDefined(this.m_orphan)) + " | pending open=" + ToString(IsDefined(this.m_openCommand)) + " | ready age=" + ToString(this.m_nativeReadyAge) + " | nav guard=" + ToString(this.m_navGuard) + " | confirm guard=" + ToString(this.m_confirmGuard);
    report += "\nNative: " + this.NativeState();
    let line: String;
    for line in this.m_trace { report += "\n" + line; };
    return report;
  }

  public func TraceNative(message: String) -> Void {
    this.TraceModal(message + " | " + this.NativeState());
  }

  public func MarkOrphan(popup: ref<SSPalettePopup>) -> Void {
    let weak: wref<SSPalettePopup> = popup;
    if !Equals(this.m_popup, weak) { this.TraceModal("unexpected uninitialize of non-active popup"); return; };
    this.m_orphan = popup;
    this.m_reopenRequested = false;
    this.TraceModal("unexpected uninitialize; defer owned token cleanup");
  }

  public func SetPopup(popup: wref<SSPalettePopup>, owner: wref<InventoryWeaponItemChooser>, command: ref<SSPaletteCommand>) -> Void {
    this.m_modalSequence += 1;
    this.m_nativeReadyAge = 0.0;
    this.m_popup = popup;
    this.TraceNative("request native Open");
    this.m_popupOwner = owner;
    this.m_popupCommand = command;
    this.m_reopenRequested = false;
    this.m_reopenOwner = null;
    this.m_reopenCommand = null;
    this.m_navGuard = 0.0;
    this.m_confirmGuard = 0.0;
    this.m_closeHeldKey = EInputKey.IK_None;
    ArrayClear(this.m_heldDirections);
  }

  public func AcquireChrome(width: Float, height: Float) -> ref<inkCanvas> {
    let i = 0;
    while i < ArraySize(this.m_chromeCache) {
      let entry = this.m_chromeCache[i];
      if AbsF(entry.width - width) < 0.1 && AbsF(entry.height - height) < 0.1 {
        let canvas = entry.canvas;
        ArrayErase(this.m_chromeCache, i);
        this.m_chromeHits += 1;
        return canvas;
      };
      i += 1;
    };
    return null;
  }

  public func ReturnChrome(canvas: ref<inkCanvas>, width: Float, height: Float) -> Void {
    if !IsDefined(this.m_screenHost) || !IsDefined(canvas) || IsDefined(canvas.GetParentWidget()) { return; };
    if ArraySize(this.m_chromeCache) >= 6 { ArrayErase(this.m_chromeCache, 0); };
    let entry = new SSPaletteChromeEntry();
    entry.canvas = canvas;
    entry.width = width;
    entry.height = height;
    ArrayPush(this.m_chromeCache, entry);
  }

  public func RecordConsumed() -> Void { this.m_consumed += 1; }
  public func RecordPostGuard() -> Void {
    this.m_postGuardHits += 1;
    if !IsDefined(this.m_popup) { this.m_releaseGuardHits += 1; };
  }

  // Keep the defaults in one place for the later settings integration.
  private func IsOpenKey(key: EInputKey) -> Bool {
    return Equals(key, EInputKey.IK_V) || Equals(key, EInputKey.IK_Pad_RightThumb);
  }

  private func IsPadInput() -> Bool {
    let player = GetPlayer(GetGameInstance());
    return IsDefined(player) && player.PlayerLastUsedPad();
  }

  private func AppearanceHintKey() -> EInputKey {
    return this.IsPadInput() ? EInputKey.IK_Pad_RightThumb : EInputKey.IK_V;
  }

  private func BlockPadOpenConflict(evt: ref<inkPointerEvent>) -> Bool {
    // R3 also backs the vanilla sort/sell-junk actions. Only intercept
    // them on a pad when the palette owns the contextual equipment focus.
    return (evt.IsAction(n"sort_list") || evt.IsAction(n"sell_junk")) && this.IsPadInput()
      && (this.m_padOpenGuard > 0.0 || IsDefined(this.m_popup) || (this.m_layoutReady && this.FocusValid()));
  }

  public func BlockInventoryNavigation(host: wref<gameuiInventoryGameController>, evt: ref<inkPointerEvent>) -> Bool {
    if !this.IsScreenHost(host) || !IsDefined(evt) { return false; };
    if this.BlockPadOpenConflict(evt) { return true; };
    let direction = SSPaletteInput.Direction(evt) > 0;
    let confirm = SSPaletteInput.ConfirmCancel(evt);
    if IsDefined(this.m_popup) { return direction || confirm || SSPaletteInput.Wheel(evt) != 0; };
    return (this.m_navGuard > 0.0 && direction) || (this.m_confirmGuard > 0.0 && confirm);
  }

  public func GuardHostInput(host: wref<gameuiInventoryGameController>, evt: ref<inkPointerEvent>, phase: Int32) -> Bool {
    if !this.BlockInventoryNavigation(host, evt) { return false; };
    if IsDefined(this.m_popup) {
      this.m_popup.Capture(evt, phase);
    } else {
      this.m_releaseGuardHits += 1;
    };
    evt.Consume();
    evt.Handle();
    this.m_hostConsumed += 1;
    return true;
  }

  public func ClearPopup(popup: wref<SSPalettePopup>) -> Void {
    if !Equals(this.m_popup, popup) { return; };
    if this.m_reopenRequested && IsDefined(this.m_screenHost) {
      this.m_reopenOwner = this.m_popupOwner;
      this.m_reopenCommand = this.m_popupCommand;
      this.m_reopenAge = 0.0;
    };
    this.m_reopenRequested = false;
    this.TraceNative("clear SkinShaker popup");
    this.m_popup = null;
    this.m_orphan = null;
    this.m_nativeReadyAge = 0.0;
    this.m_popupOwner = null;
    this.m_popupCommand = null;
    this.m_rawKey = EInputKey.IK_None;
    this.m_closeHeldKey = EInputKey.IK_None;
    ArrayClear(this.m_heldDirections);
    // Never leave any permanent input flag after releasing the native modal.
    this.m_navGuard = 0.35;
    this.m_confirmGuard = 0.35;
    this.m_openCooldown = 0.08;
    this.RestoreHints();
  }

  public func SetDiagnostics(secondary: Bool, status: String) -> Void {
    if secondary { this.m_secondaryDiagnostic = status; } else { this.m_primaryDiagnostic = status; };
  }

  public func Diagnostics() -> String {
    let primary = this.m_primaryDiagnostic;
    let secondary = this.m_secondaryDiagnostic;
    if IsDefined(this.m_right) { primary += this.m_right.SSTabStatus(); };
    if IsDefined(this.m_left) { secondary += this.m_left.SSTabStatus(); };
    return "Primary: " + primary + "\nSecondary: " + secondary + "\nInput: " + this.m_inputDiagnostic + " | hint: " + this.m_hintDiagnostic + " | consumed: " + ToString(this.m_consumed) + " | host guard: " + ToString(this.m_hostConsumed) + " | post guard: " + ToString(this.m_postGuardHits) + " | late events: " + ToString(this.m_releaseGuardHits) + " | modal: " + ToString(IsDefined(this.m_popup)) + " | chrome cache: " + ToString(ArraySize(this.m_chromeCache)) + " hits: " + ToString(this.m_chromeHits) + "\nGeometry: " + this.m_geometryDiagnostic + "\nShapes: " + this.ShapeStatus();
  }

  public func TextureDiagnostics() -> String {
    let report = "";
    if IsDefined(this.m_right) { report += "Primary " + this.m_right.SSTextureReport(); };
    if IsDefined(this.m_left) { report += "\nSecondary " + this.m_left.SSTextureReport(); };
    return StrLen(report) > 0 ? report : "Open an equipped weapon's detail screen first.";
  }

  private func SetFocus(owner: wref<InventoryWeaponItemChooser>, mode: Int32) -> Void {
    this.m_focusOwner = owner;
    this.m_focusMode = mode;
    if IsDefined(owner) && mode > 0 { this.m_focusItem = owner.SSFocusIdentity(mode); };
  }

  private func FocusFromTile(tile: wref<inkWidget>) -> Void {
    let rightMode: Int32;
    let leftMode: Int32;
    if IsDefined(this.m_right) { rightMode = this.m_right.SSModeForTile(tile); };
    if IsDefined(this.m_left) { leftMode = this.m_left.SSModeForTile(tile); };
    if rightMode > 0 && leftMode == 0 { this.SetFocus(this.m_right, rightMode); } else {
      if leftMode > 0 && rightMode == 0 { this.SetFocus(this.m_left, leftMode); } else { this.SetFocus(null, 0); };
    };
  }

  public func HoverTile(host: wref<gameuiInventoryGameController>, tile: wref<inkWidget>) -> Void {
    // Hover-out may be synthetic (tile refresh or opening a tooltip).
    // Only a new real item focus supersedes the last one.
    if !this.IsScreenHost(host) || !IsDefined(tile) || IsDefined(this.m_popup) { return; };
    this.m_hoveredTile = tile;
    this.FocusFromTile(tile);
  }

  private func UpdateFocusedTab() -> Void {
    if !IsDefined(this.m_focusOwner) && IsDefined(this.m_hoveredTile) { this.FocusFromTile(this.m_hoveredTile); };
    let rightMode: Int32;
    let leftMode: Int32;
    let owner: wref<InventoryWeaponItemChooser>;
    let mode: Int32;
    if IsDefined(this.m_right) { rightMode = this.m_right.SSHoveredTabMode(); };
    if IsDefined(this.m_left) { leftMode = this.m_left.SSHoveredTabMode(); };
    if rightMode > 0 && leftMode == 0 { owner = this.m_right; mode = rightMode; };
    if leftMode > 0 && rightMode == 0 { owner = this.m_left; mode = leftMode; };
    if IsDefined(owner) && (!Equals(owner, this.m_lastTabOwner) || mode != this.m_lastTabMode) {
      this.SetFocus(owner, mode);
    };
    this.m_lastTabOwner = owner;
    this.m_lastTabMode = mode;
  }

  private func FocusValid() -> Bool {
    return IsDefined(this.m_focusOwner) && (Equals(this.m_focusOwner, this.m_right) || Equals(this.m_focusOwner, this.m_left)) && this.m_focusOwner.SSFocusMatches(this.m_focusMode, this.m_focusItem);
  }

  public func SetGeometryDiagnostic(message: String) -> Void { this.m_geometryDiagnostic = message; }
  public func HasClosingKeyHeld() -> Bool { return !Equals(this.m_closeHeldKey, EInputKey.IK_None) || ArraySize(this.m_heldDirections) > 0; }

  private func IsDirectionKey(key: EInputKey) -> Bool {
    return Equals(key, EInputKey.IK_Left) || Equals(key, EInputKey.IK_Right) || Equals(key, EInputKey.IK_Up) || Equals(key, EInputKey.IK_Down);
  }

  private cb func OnSSRawKey(evt: ref<KeyInputEvent>) {
    if !this.m_ready || !IsDefined(this.m_screenHost) || !IsDefined(evt) { return; };
    let key = evt.GetKey();
    let openKey = this.IsOpenKey(key);
    let padOpen = Equals(key, EInputKey.IK_Pad_RightThumb);
    let direction = this.IsDirectionKey(key);
    let confirm = Equals(key, EInputKey.IK_Enter) || Equals(key, EInputKey.IK_C) || Equals(key, EInputKey.IK_Escape);
    if Equals(evt.GetAction(), EInputAction.IACT_Release) {
      if padOpen && this.m_padOpenGuard > 0.0 { this.m_padOpenGuard = 0.10; };
      if Equals(key, this.m_closeHeldKey) { this.m_closeHeldKey = EInputKey.IK_None; };
      if ArrayContains(this.m_heldDirections, key) { ArrayRemove(this.m_heldDirections, key); };
      if IsDefined(this.m_popup) && (direction || confirm) { this.m_popup.NoteInputActivity(); };
      return;
    };
    if !Equals(evt.GetAction(), EInputAction.IACT_Press) || evt.IsShiftDown() || evt.IsControlDown() || evt.IsAltDown() { return; };
    if padOpen && (IsDefined(this.m_popup) || (this.m_layoutReady && this.FocusValid())) { this.m_padOpenGuard = 0.20; };
    if IsDefined(this.m_popup) {
      if openKey {
        if this.m_popup.IsClosing() { this.m_reopenRequested = true; };
        return;
      };
      if direction && !ArrayContains(this.m_heldDirections, key) { ArrayPush(this.m_heldDirections, key); };
      if confirm { this.m_closeHeldKey = key; };
      if direction || confirm { this.m_popup.NoteInputActivity(); };
      this.m_rawKey = key;
    } else {
      // A genuinely new physical press is not a delayed native event.
      if direction { this.m_navGuard = 0.0; };
      if confirm { this.m_confirmGuard = 0.0; };
      if openKey { this.m_rawKey = key; };
    };
  }

  private func RemoveHint() -> Void {
    if IsDefined(this.m_hintRow) {
      let parent = this.m_hintRow.GetParentWidget() as inkCompoundWidget;
      if IsDefined(parent) { parent.RemoveChild(this.m_hintRow); };
    };
    this.m_hintRow = null;
    this.m_hintController = null;
    this.m_hintKey = EInputKey.IK_None;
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
    this.m_hintDiagnostic = "picker hints " + NameToString(this.m_pickerHintRow.GetName()) + "; shown=" + ToString(SSPaletteUI.Visible(this.m_pickerHintRow));
  }

  private func UpdateHint(active: wref<InventoryItemModeLogicController>, step: Float) -> Void {
    if IsDefined(this.m_popup) {
      this.UpdatePickerHints(active);
      return;
    };
    if IsDefined(this.m_pickerHintRow) || IsDefined(this.m_hiddenHints) { this.RestoreHints(); };
    let show = this.m_layoutReady && this.FocusValid();
    if !show || !IsDefined(active) {
      if IsDefined(this.m_hintRow) { this.RemoveHint(); };
      this.m_hintRetry = 0.0;
      this.m_hintDiagnostic = "hidden";
      return;
    };
    let hints = active.SSGetButtonHints();
    if !IsDefined(hints) {
      if IsDefined(this.m_hintRow) { this.RemoveHint(); };
      this.m_hintDiagnostic = "native hints unavailable";
      return;
    };
    let holder = hints.SSPickerHintHolder();
    let key = this.AppearanceHintKey();
    let label = Equals(key, EInputKey.IK_Pad_RightThumb) ? "R3" : "V";
    if IsDefined(holder) && IsDefined(this.m_hintRow) && Equals(this.m_hintController, hints) && Equals(this.m_hintRow.GetParentWidget(), holder) {
      // Do not call native AddButtonHint/SetData again on repeated hover
      // notifications. Change just our glyph if the active device changed.
      if !Equals(this.m_hintKey, key) && hints.SSSetAppearanceHintKey(this.m_hintRow, key) { this.m_hintKey = key; };
      if !hints.IsVisible() { hints.Show(); };
      this.m_hintDiagnostic = label + " native key retained";
      return;
    };
    this.RemoveHint();
    if this.m_hintRetry > 0.0 { this.m_hintRetry -= step; return; };
    let row = hints.SSCreateAppearanceHint(key);
    if IsDefined(row) {
      this.m_hintRow = row;
      this.m_hintController = hints;
      this.m_hintKey = key;
      if !hints.IsVisible() { hints.Show(); };
      this.m_hintDiagnostic = label + " native key row spawned";
      this.m_hintRetry = 0.10;
    } else {
      this.m_hintDiagnostic = "native raw-key hint unavailable";
      this.m_hintRetry = 0.15;
    };
  }

  private func ProcessRawKey() -> Void {
    if this.m_openCooldown > 0.0 && this.IsOpenKey(this.m_rawKey) { return; };
    let key = this.m_rawKey;
    this.m_rawKey = EInputKey.IK_None;
    if Equals(key, EInputKey.IK_None) || !IsDefined(this.m_screenHost) { return; };
    if IsDefined(this.m_popup) {
      this.m_popup.QueueRawKey(key);
      return;
    };
    if !this.IsOpenKey(key) { return; };
    let label = Equals(key, EInputKey.IK_Pad_RightThumb) ? "R3" : "V";
    if !this.CanOpen() { this.m_inputDiagnostic = label + " received; palette busy"; return; };
    if this.FocusValid() && this.m_focusOwner.SSRequestHotkey(this.m_focusMode) {
      this.m_inputDiagnostic = label + (this.m_focusMode == 2 ? ": focused scope" : ": focused weapon");
    } else {
      this.m_inputDiagnostic = label + " received; no unique settled target";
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
    this.m_consumed = 0;
    this.m_hoveredTile = null;
    this.SetFocus(null, 0);
    this.m_lastTabOwner = null;
    this.m_lastTabMode = 0;
    this.m_padOpenGuard = 0.0;
    this.m_rawKey = EInputKey.IK_None;
    this.m_closeHeldKey = EInputKey.IK_None;
    ArrayClear(this.m_heldDirections);
    this.m_navGuard = 0.0;
    this.m_confirmGuard = 0.0;
    this.m_openCooldown = 0.0;
    this.m_nativeReadyAge = 0.0;
    this.m_chromeHits = 0;
    this.m_releaseGuardHits = 0;
    this.m_postGuardHits = 0;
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
    this.m_openWaitAge = 0.0;
    this.TraceModal("queued open request");
    return true;
  }

  public func CancelUI() -> Void {
    this.m_screenHost = null;
    this.m_layoutReady = false;
    this.m_layoutRetries = 0;
    this.m_hoveredTile = null;
    this.SetFocus(null, 0);
    this.m_lastTabOwner = null;
    this.m_lastTabMode = 0;
    this.m_padOpenGuard = 0.0;
    this.m_rawKey = EInputKey.IK_None;
    this.m_closeHeldKey = EInputKey.IK_None;
    ArrayClear(this.m_heldDirections);
    this.m_navGuard = 0.0;
    this.m_confirmGuard = 0.0;
    this.m_openCooldown = 0.0;
    this.m_nativeReadyAge = 0.0;
    this.m_reopenRequested = false;
    this.m_reopenOwner = null;
    this.m_reopenCommand = null;
    ArrayClear(this.m_chromeCache);
    this.m_update = null;
    this.m_openOwner = null;
    this.m_openCommand = null;
    this.m_removeOverlay = true;
    // Do not change widget visibility on the native event stack.
    if IsDefined(this.m_popup) { this.m_popup.Invalidate(); };
    this.m_primaryDiagnostic = "Detail screen closed";
    this.m_secondaryDiagnostic = "Detail screen closed";
  }

  private func RemoveOverlay() -> Void {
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
    this.m_traceTime += step;
    let nativeReady = IsDefined(this.m_screenHost) && this.NativeLayerReady();
    if !Equals(this.m_nativeWasReady, nativeReady) {
      this.m_nativeWasReady = nativeReady;
      if IsDefined(this.m_screenHost) { this.TraceNative(nativeReady ? "native layer ready" : "native layer busy"); };
    };
    if !IsDefined(this.m_popup) && nativeReady { this.m_nativeReadyAge += step; } else { this.m_nativeReadyAge = 0.0; };
    if this.m_navGuard > 0.0 { this.m_navGuard -= step; };
    if this.m_confirmGuard > 0.0 { this.m_confirmGuard -= step; };
    if this.m_openCooldown > 0.0 { this.m_openCooldown -= step; };
    if this.m_padOpenGuard > 0.0 { this.m_padOpenGuard -= step; };
    if !IsDefined(this.m_popup) && this.m_navGuard <= 0.0 { ArrayClear(this.m_heldDirections); };
    if this.m_removeOverlay {
      if IsDefined(this.m_popup) { this.m_popup.Cancel(); };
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
      if IsDefined(this.m_reopenCommand) && this.CanOpen() {
        this.m_reopenAge += step;
        if IsDefined(this.m_reopenOwner) && (Equals(this.m_reopenOwner, this.m_right) || Equals(this.m_reopenOwner, this.m_left)) {
          if this.m_reopenOwner.SSRequestReopen(this.m_reopenCommand) {
            this.m_reopenOwner = null;
            this.m_reopenCommand = null;
          };
        };
        if this.m_reopenAge >= 0.65 || IsDefined(this.m_popup) {
          this.m_reopenOwner = null;
          this.m_reopenCommand = null;
        };
      };
      if !IsDefined(this.m_popup) { this.UpdateFocusedTab(); };
      this.ProcessRawKey();
    };
    // Finish a queued native detach even if the inventory has just exited.
    if IsDefined(this.m_orphan) { this.m_orphan.TickInput(step); } else {
      if IsDefined(this.m_popup) { this.m_popup.TickInput(step); };
    };
    if IsDefined(this.m_screenHost) {
      this.UpdateHint(active, step);
    };
    if IsDefined(this.m_openCommand) {
      this.m_openWaitAge += step;
      if !IsDefined(this.m_screenHost) || !IsDefined(active) || !IsDefined(this.m_openOwner) || (!Equals(this.m_openOwner, this.m_right) && !Equals(this.m_openOwner, this.m_left)) {
        this.m_openOwner = null;
        this.m_openCommand = null;
      } else {
        // Wait for the observed native wrapper and notification parent
        // to detach, not merely for our own popup flag to clear.
        if !IsDefined(this.m_popup) && this.m_nativeReadyAge >= 0.05 && this.m_openCooldown <= 0.0 && !IsDefined(this.m_pending) {
          let owner = this.m_openOwner;
          let openCommand = this.m_openCommand;
          this.m_openOwner = null;
          this.m_openCommand = null;
          owner.SSOpenPalette(openCommand);
        } else {
          if this.m_openWaitAge >= 1.50 {
            this.TraceNative("open abandoned: notification layer not ready");
            this.m_inputDiagnostic = "native notification layer not ready";
            this.m_openOwner = null;
            this.m_openCommand = null;
          };
        };
      };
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
