// UI-шар: сам попап зі сіткою скінів, повідомлення-попап, дрібні
// текстові хелпери. Логіка/дані (SCPSelectionService,
// SCPInventoryVariants, SCPCommandBridge, SCPBridgeStateService)
// лишаються в Core/WeaponSkinChanger.reds - обидва файли
// компілюються в одному глобальному просторі redscript, тож
// перехресні виклики (SCPSelectionService.Get(), SCPCommandBridge.


import Codeware.UI.*

// * UI попап: сітка скінів + повідомлення. Логіка — у Core/WeaponSkinChanger.reds.

abstract class SCPUILabels {
  public static func CurrentVariantSuffix(isCrafted: Bool) -> String {
    if isCrafted {
      return SCPLocalization.Text("popup.suffix_crafted_base");
    }

    return SCPLocalization.Text("popup.suffix_current_reroll");
  }
}

// 1.7.8-cwc-test1: one tab of the picker - "game", "pack:<name>" (a look record's .scpPack text flat) or "colours".
class SCPPickerTab extends IScriptable {
  public let key: String;
  public let label: String;
  public let looks: array<ref<SCPVariantOption>>;

  public static func Create(key: String, label: String) -> ref<SCPPickerTab> {
    let self: ref<SCPPickerTab> = new SCPPickerTab();
    self.key = key;
    self.label = label;
    return self;
  }

  // The look pack a look record belongs to ("" = the game's looks and SCP's own). Open format: Items.SCPX_... records
  // carry it; today the Gold test looks (r6/tweaks/_skinchangerplus_gold_looks.yaml).
  public static func PackOf(lookId: String) -> String {
    if StrLen(lookId) == 0 {
      return "";
    }
    return TweakDBInterface.GetString(TDBID.Create(lookId + ".scpPack"), "");
  }

  public func Holds(lookId: String) -> Bool {
    for look in this.looks {
      if Equals(look.id, lookId) {
        return true;
      }
    }
    return false;
  }
}

class SCPInventoryPopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_weaponNameText: ref<inkText>;
  private let m_statusText: ref<inkText>;
  private let m_cellButtons: array<ref<SimpleButton>>;
  private let m_cellLabels: array<ref<inkText>>;
  private let m_cellPanels: array<ref<inkVerticalPanel>>;
  private let m_cellHighlights: array<ref<inkRectangle>>;
  private let m_cellIcons: array<ref<inkImage>>;
  private let m_cellIconicBacks: array<ref<inkImage>>;
  private let m_pageIndicatorText: ref<inkText>;
  private let m_prevPageButton: ref<SimpleButton>;
  private let m_nextPageButton: ref<SimpleButton>;
  private let m_allVariants: array<ref<SCPVariantOption>>;
  private let m_currentPage: Int32;
  // Which cell the player has picked but not yet applied (-1 = none).
  private let m_selectedIndex: Int32;
  private let m_applyButton: ref<SimpleButton>;
  private let m_previewButton: ref<SimpleButton>;
  // Controller focus: which cell on the current page the D-pad is on.
  private let m_focusSlot: Int32;
  private let m_cellFocusBars: array<ref<inkRectangle>>;
  private let m_pageCount: Int32;
  private let m_commandQueued: Bool;

  // Two layouts. Text cells: 3 x 3 wide buttons. Picture cells (when the weapon's
  // looks ship thumbnails): 5 x 2 with the name underneath. The picture is about
  // 2.6:1 like the 496x192 renders (a 2:1 cell left long guns small with empty space
  // above and below). Ten per page fits almost every gun's looks on one page.
  // Sizes are in the UI's 3840-wide units, so a cell is about 200 px wide at 1080p.
  private let m_thumbMode: Bool;

  // Scope mode. The same popup, listing the looks of the scope fitted to the weapon instead of the
  // weapon's own. Set by the Scope Skin button before Open(); "" means the normal weapon picker.
  // Everything downstream - paging, focus, APPLY, CLOSE - is shared, because a look is a look.
  private let m_scopeMode: Bool;
  // The Krausser bonus button's target: this gun's look with the bonus flipped ("" = no button).
  private let m_krausserTwin: String;
  private let m_hasBonus: Bool;
  private let m_bonusAvailable: Bool;
  // Opened only for the GUN UPGRADES / ATTACHMENTS rows (SCPExtras.UpgradesOnlyPicker): one cell, the gun's own look.
  private let m_upgradesOnly: Bool;
  // gun-only buttons greyed out because the weapon is melee (AddExtrasButton)
  private let m_greyedButtons: array<CName>;
  private let m_wornLook: String;
  private let m_scopeRecordId: String;
  // Gameplay extras row (1.5.0): "Mod slots: n of 6" next to the slot buttons.
  private let m_extrasCountText: ref<inkText>;
  private let m_lastExtrasAction: Int32;
  private let m_lastExtrasTime: Float;
  private let m_pagerPanel: ref<inkHorizontalPanel>;
  // Krausser bonus done IN PLACE (Gary, 2 Oct: "not as smooth as TIER 5++"): the button, and "a swap is running"
  private let m_bonusButton: ref<SimpleButton>;
  private let m_bonusPending: Bool;
  // 1.6.6 SKINS ONLY (Gary, 23 Oct; promised to n1truss): a footer button hides / shows the GUN UPGRADES and ATTACHMENTS
  // strips, remembered in SCPStorageService.SkinsOnly(). While hidden their buttons and keys do nothing.
  private let m_upgradesBox: ref<inkCanvas>;
  private let m_attachmentsBox: ref<inkCanvas>;
  private let m_skinsOnlyButton: ref<SimpleButton>;
  private let m_uninstallButton: ref<SimpleButton>;       // 1.7.9-test12 PREPARE TO UNINSTALL (left end of the look row)
  private let m_lastUninstallClick: Float;
  private let m_upgradesHidden: Bool;
  private let m_lastToggleTime: Float;
  // 1.7.5-test4 (Bigdaddygas, 4 Nov: "open the skin menu, close without selecting -> menus frozen, restart"). The
  // menus stay blocked until Codeware's popup notification is closed, and that only happens when the popup's 0.25 s
  // fade-out reports OnFinish (CustomPopup.OnHideFinish -> OnHidden -> token callback). Two ways our picker could
  // lose that callback: (1) closed during its 0.5 s fade-in - the fade-in's OnShowFinish then clears
  // m_transitionAnimProxy, which by then holds the FADE-OUT, so nothing keeps that animation's proxy alive; the
  // picker is reopened after a 3D preview by the preview's own Esc/B, and the RELEASE of that same key lands on
  // the new picker inside its fade-in - "closed without selecting", and only sometimes (how long the key is held).
  // (2) Close() twice (a click + Cross / select on CLOSE): a second fade-out replaced the first one's proxy.
  // So: one Close() only, the fade-out proxy is held here, a late fade-in finish leaves it alone, a cancel in the
  // first half second is ignored.
  private let m_scpOpenTime: Float;
  private let m_scpClosing: Bool;
  private let m_scpHideProxy: ref<inkAnimProxy>;
  // 1.7.8-test1 PICKER SAFETY NET (TheAlmightyPebble 11 Nov, Bigdaddygas 5 Nov: Esc on the picker -> inventory
  // locked; Gary never hit it). If the close chain above still breaks somewhere, SCPPickerGuard finishes it ~1 s
  // after Close() (PickerSafetyNet.reds). Every step is written to r6\storages\shared\SkinChangerPlus.picker.txt.
  private let m_scpGen: Int32;            // which picker this is (SCPPickerGuard counts them)
  private let m_scpCloseBy: String;       // who asked to close (Esc / button / game) - for the trace
  private let m_scpCloseTime: Float;
  private let m_scpDetached: Bool;        // OnDetach ran
  private let m_scpHideStarted: Bool;     // OnHide ran (the fade-out started)
  private let m_scpHiddenDone: Bool;      // OnHidden ran (the menu's popup notification is closed)
  private let m_scpForced: Bool;          // the safety net finished the close
  // RESTORE ALL: the attachments and mods go back first (Lua); the gun's own RESTORE DEFAULT runs when that is done,
  // so mods in added slots are restored before those slots are taken away

  // 1.7.8-cwc-test1 PICKER TABS (docs\OPEN-FORMAT-PLAN.md section 5). A gun's looks are sorted by where they come from:
  // "GAME" (the game's looks + SCP's own extras), one tab per look pack (the record's .scpPack text flat - today the
  // Gold test looks), and COLOURS (Custom Weapon Colours presets, PREVIEW). The strip shows only when there is more
  // than one source. m_allVariants is always the CURRENT tab's looks (everything downstream - paging, focus, APPLY -
  // works on it unchanged); m_everyLook keeps all real looks for the gun-wide checks (Krausser twin, random looks).
  // The grid is sized for the BIGGEST tab (m_layoutCount), so switching tabs never changes the window's size.
  private let m_everyLook: array<ref<SCPVariantOption>>;
  private let m_tabs: array<ref<SCPPickerTab>>;
  private let m_tab: Int32;
  private let m_tabFocus: Bool;          // the D-pad / arrow keys are on the tab strip (up from the top row)
  private let m_layoutCount: Int32;
  private let m_tabButtons: array<ref<SimpleButton>>;
  private let m_tabActiveBars: array<ref<inkRectangle>>;
  private let m_tabFocusBars: array<ref<inkRectangle>>;
  private let m_cellStripes: array<ref<inkHorizontalPanel>>;   // colour stripes on each cell (COLOURS tab only)
  private let m_cellBadges: array<ref<inkText>>;               // 1.7.9-test5: "Gold" / "Metal" on a COLOURS cell

  public func SetScopeMode(scopeRecordId: String) -> Void {
    this.m_scopeRecordId = scopeRecordId;
    this.m_scopeMode = StrLen(scopeRecordId) > 0;
  }

  // Scope pictures are 4:3, not the guns' 496:192, so scope picture mode has its own cell: 6 x 2 cells of
  // 330 keeps the grid as wide as the weapon one (6*330 + 5*14 = 2050 vs 2056) and fits the biggest scope
  // (sniper_01, 11 looks) on one page.
  private func IsScopeThumbs() -> Bool { return this.m_thumbMode && this.m_scopeMode; }
  // Gun pictures: at least 2 rows so a short list doesn't sit in a mostly empty grid (Gary, 1 Oct).
  // 1.5.0 (Gary, 2 Oct): no paging when it fits - the grid grows a row at a time, up to what the screen holds
  // (gun pictures 5 rows = 25 looks, scope pictures 3 x 6, text cells 6 x 3). Only a gun with more looks than
  // that pages, and only then do the arrows show (RefreshPageIndicator).
  private func GetPageSize() -> Int32 {
    let cols: Int32 = this.GetGridColumns();
    let rows: Int32 = (this.LayoutCount() + cols - 1) / cols;
    if this.IsScopeThumbs() {
      return cols * Max(2, Min(rows, 3));
    }
    // 1.6.6-test8 (Gary: "1 page with all the skins"): the window is centred now (test5), so up to 6 rows of gun
    // pictures fit a 1080p screen with both upgrade strips. More than 30 looks get more, narrower columns
    // (GetGridColumns) instead of pages; only past 8 x 6 = 48 looks does it page.
    // 1.7.8-cwc-test1: with the tab strip on screen one row less (5), so the window stays as tall as before.
    if this.m_thumbMode {
      return cols * Max(2, Min(rows, this.HasTabs() ? 5 : 6));
    }
    return cols * Max(3, Min(rows, 6));
  }
  private func GetGridColumns() -> Int32 {
    if this.IsScopeThumbs() {
      return 6;
    }
    if this.m_thumbMode {
      return Max(5, Min(8, (this.LayoutCount() + 5) / 6));
    }
    return 3;
  }
  // How many cells the grid is laid out for: the biggest tab when there are tabs, else this gun's looks.
  private func LayoutCount() -> Int32 {
    return this.HasTabs() ? this.m_layoutCount : ArraySize(this.m_allVariants);
  }
  private func HasTabs() -> Bool {
    return ArraySize(this.m_tabs) > 1;
  }
  // Gun pictures: 400 x 160 at 5 columns; with more columns the cells shrink so the grid keeps its width (2056).
  private func GetButtonWidth() -> Float {
    if this.IsScopeThumbs() {
      return 330.0;
    }
    if this.m_thumbMode {
      let cols: Int32 = this.GetGridColumns();
      return cols <= 5 ? 400.0 : (2056.0 - 14.0 * Cast<Float>(cols - 1)) / Cast<Float>(cols);
    }
    return 440.0;
  }
  private func GetButtonHeight() -> Float {
    if this.IsScopeThumbs() {
      return 248.0;
    }
    return this.m_thumbMode ? 160.0 * this.GetButtonWidth() / 400.0 : 64.0;
  }
  // Picture height over width: the renders are 400x300 for scopes, 496x192 for guns.
  private func GetIconAspect() -> Float { return this.IsScopeThumbs() ? 300.0 / 400.0 : 192.0 / 496.0; }
  private func GetPopupWidth() -> Float { return 1800.0; }
  private func GetPopupHeight() -> Float { return 1000.0; }
  private func GetCellSpacing() -> Float { return 14.0; }
  // The status line lives in a box of this fixed height. It used to size itself to
  // its text, so a long message widened the whole popup and a short one shrank it
  // again - that was the window jumping when a look was picked.
  private func GetStatusHeight() -> Float { return 64.0; }

  private func GetDefaultStatus() -> String {
    if !this.m_scopeMode {
      let iconicSelection = SCPSelectionService.Get();
      if IsDefined(iconicSelection) && iconicSelection.IsIconic() {
        return SCPLocalization.Text("status.default_iconic");
      }
    }
    if this.m_scopeMode {
      let selection = SCPSelectionService.Get();
      // Scopes from other mods (Craft All Scope Variants and the like) are offered, but applying a
      // look rebuilds the scope from the vanilla record, so its quality can change. Say so before
      // they click rather than after - the same call the crafted-weapon warning makes.
      if IsDefined(selection) && selection.IsScopeForeign() {
        return SCPLocalization.Text("popup.scope_foreign");
      }
      return SCPLocalization.Text("status.default_scope");
    }
    if this.m_upgradesOnly {
      return SCPLocalization.Text(this.UpgradesOnlyStatusKey());
    }
    if this.HasRandomLooks() {
      return SCPLocalization.Text("status.default_random");
    }
    // The bonus button's key, said in words: its icon is the game's own Backspace arrow on a keyboard,
    // which Gary found unclear (29 Sep). Only on guns that show the button.
    if this.m_bonusAvailable && !this.m_upgradesHidden {
      return SCPLocalization.Text("status.default_bonus");
    }
    return SCPLocalization.Text("status.default");
  }

  private func HasRandomLooks() -> Bool {
    let i: Int32 = 0;
    while i < ArraySize(this.m_everyLook) {
      if StrContains(this.m_everyLook[i].label, "(random)") {
        return true;
      }
      i += 1;
    }
    return false;
  }

  private func GetGridTotalWidth() -> Float {
    return this.GetButtonWidth() * Cast<Float>(this.GetGridColumns()) + this.GetCellSpacing() * Cast<Float>(this.GetGridColumns() - 1);
  }

  protected cb func OnCreate() {
    let bridgeState = SCPBridgeStateService.Get();

    super.OnCreate();
    // Codeware puts the popup's top edge at a fixed 600 px (of 2160) and lets it grow downward, so a tall picker
    // sat low and its bottom strips went off screen (Gary, 26 Oct). Centre it on the screen whatever its height.
    if IsDefined(this.m_container) {
      this.m_container.SetAnchor(inkEAnchor.Centered);
      this.m_container.SetAnchorPoint(Vector2(0.5, 0.5));
      this.m_container.SetMargin(inkMargin(0.0, 0.0, 0.0, 0.0));
    }
    this.m_commandQueued = false;
    this.m_currentPage = 0;
    this.m_selectedIndex = -1;
    this.m_focusSlot = 0;
    this.m_scpOpenTime = SCPInventoryPopup.Now();
    this.m_scpClosing = false;
    this.m_scpGen = SCPPickerGuard.NewPicker();
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);
    }
    this.LoadVariants();
    this.BuildContent();
    this.ApplyResume();
    let picker = SCPSelectionService.Get();
    if IsDefined(picker) {
      picker.SetOpenPicker(this);
    }
    SCPPickerLog.Line(this.m_scpGen, "OPEN (" + SCPModInfo.Version() + ") "
      + (this.m_scopeMode ? "scope picker" : (this.m_upgradesOnly ? "upgrades-only picker" : "gun picker"))
      + ", " + ToString(ArraySize(this.m_allVariants)) + " looks, token set " + ToString(IsDefined(this.m_notificationToken)));

    // ? SetSize на InMenuPopup не підтверджено Codeware API — залишено як референс
    //!this.GetRootWidget().SetSize(Vector2(this.GetPopupWidth(), this.GetPopupHeight()));
  }

  protected cb func OnUninitialize() -> Bool {
    let bridgeState = SCPBridgeStateService.Get();
    let picker = SCPSelectionService.Get();
    if IsDefined(picker) {
      picker.SetOpenPicker(null);
    }
    SCPPickerLog.Line(this.m_scpGen, "OnUninitialize (closing " + ToString(this.m_scpClosing)
      + ", OnHidden ran " + ToString(this.m_scpHiddenDone) + ")");

    if !this.m_commandQueued && IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }
  }

  private static func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
  }

  // Every way out of the picker ends here (CLOSE, Esc / B via InMenuPopup.Cancel, APPLY, PREVIEW...). Only the
  // first call closes: a second HideCustomPopupEvent started a second fade-out over the first.
  public func Close() {
    let by: String = StrLen(this.m_scpCloseBy) > 0 ? this.m_scpCloseBy : "game / other";
    this.m_scpCloseBy = "";
    if this.m_scpClosing {
      SCPPickerLog.Line(this.m_scpGen, "Close again by " + by + " - ignored (already closing)");
      return;
    }
    this.m_scpClosing = true;
    this.m_scpCloseTime = SCPInventoryPopup.Now();
    SCPPickerLog.Line(this.m_scpGen, "Close by " + by + " (open " + SCPPickerLog.Secs(this.m_scpCloseTime - this.m_scpOpenTime)
      + " s, token set " + ToString(IsDefined(this.m_notificationToken)) + ")");
    // test switch only (GetMod("SkinChangerPlus").test_picker_lock(2)): lose the close request on purpose
    if SCPPickerGuard.TakeTestLock(2) {
      SCPPickerLog.Line(this.m_scpGen, "TEST: close request dropped on purpose (simulates OnDetach never running)");
    } else {
      super.Close();
    }
    SCPPickerGuard.Watch(this);
  }

  // A Close() that says who asked, for the trace (SkinChangerPlus.picker.txt).
  private func CloseBy(who: String) -> Void {
    this.m_scpCloseBy = who;
    this.Close();
  }

  public func ScpGen() -> Int32 { return this.m_scpGen; }
  public func ScpHiddenDone() -> Bool { return this.m_scpHiddenDone; }

  protected cb func OnDetach() {
    this.m_scpDetached = true;
    SCPPickerLog.Line(this.m_scpGen, "OnDetach" + (this.m_scpClosing ? "" : " (no Close() before it - the game took the popup down)"));
    super.OnDetach();
  }

  // The fade-out: keep its proxy alive ourselves, whatever happens to m_transitionAnimProxy.
  protected cb func OnHide() {
    super.OnHide();
    this.m_scpHideStarted = true;
    this.m_scpHideProxy = this.m_transitionAnimProxy;
    SCPPickerLog.Line(this.m_scpGen, "OnHide (fade-out started, proxy " + ToString(IsDefined(this.m_scpHideProxy)) + ")");
    // test switch only (test_picker_lock(1)): lose the fade-out's finish on purpose
    if IsDefined(this.m_scpHideProxy) && SCPPickerGuard.TakeTestLock(1) {
      this.m_scpHideProxy.UnregisterFromAllCallbacks(inkanimEventType.OnFinish);
      SCPPickerLog.Line(this.m_scpGen, "TEST: fade-out finish dropped on purpose (simulates OnHideFinish never running)");
    }
  }

  protected cb func OnHideFinish(animProxy: ref<inkAnimProxy>) -> Bool {
    if this.m_scpHiddenDone {
      return true;        // the safety net already finished this close
    }
    SCPPickerLog.Line(this.m_scpGen, "OnHideFinish" + (this.m_scpForced ? " (run by the safety net)" : ""));
    return super.OnHideFinish(animProxy);
  }

  // SCPPickerGuard, ~1 s after Close() when OnHidden has not run: finish the close ourselves so the menu's popup
  // notification closes and input comes back. Codeware's own path stays the normal one; this only runs when it broke.
  public func ScpSafetyNet(via: String) -> Void {
    let missing: String;
    let proxy: ref<inkAnimProxy>;
    let manager: ref<CustomPopupManager>;
    if this.m_scpHiddenDone {
      return;
    }
    if !this.m_scpDetached {
      missing = "OnDetach (the close request never reached the popup)";
    } else {
      if !this.m_scpHideStarted {
        missing = "OnHide (no fade-out)";
      } else {
        missing = "OnHideFinish (the fade-out never finished)";
      }
    }
    SCPPickerLog.Line(this.m_scpGen, "!!!!! SAFETY NET FIRED (" + via + ", " + SCPPickerLog.Secs(SCPInventoryPopup.Now() - this.m_scpCloseTime)
      + " s after Close) - missing step: " + missing + ", token set " + ToString(IsDefined(this.m_notificationToken)) + " !!!!!");
    this.m_scpForced = true;
    if !this.m_scpDetached {
      manager = CustomPopupManager.GetInstance();
      if IsDefined(manager) {
        manager.HidePopup(this);
      }
      SCPPickerLog.Line(this.m_scpGen, "safety net: HidePopup asked, OnDetach ran now " + ToString(this.m_scpDetached));
    }
    if this.m_scpHiddenDone {
      return;
    }
    proxy = this.m_scpHideProxy;
    if !IsDefined(proxy) {
      proxy = this.m_transitionAnimProxy;
    }
    if IsDefined(proxy) {
      proxy.UnregisterFromAllCallbacks(inkanimEventType.OnFinish);
      proxy.Stop();
    }
    this.OnHideFinish(proxy);
    SCPPickerLog.Line(this.m_scpGen, "safety net: done, OnHidden ran " + ToString(this.m_scpHiddenDone));
  }

  // The fade-in finishing AFTER a close began must not clear the fade-out's proxy (CustomPopup.OnShowFinish
  // sets m_transitionAnimProxy = null) nor run OnShown on a popup that is going away.
  protected cb func OnShowFinish(animProxy: ref<inkAnimProxy>) -> Bool {
    if this.m_scpClosing {
      return true;
    }
    return super.OnShowFinish(animProxy);
  }

  protected cb func OnHidden() {
    if this.m_scpHiddenDone {
      return;
    }
    this.m_scpHiddenDone = true;
    this.m_scpHideProxy = null;
    SCPPickerLog.Line(this.m_scpGen, "OnHidden" + (this.m_scpForced ? " (safety net)" : "") + " - "
      + SCPPickerLog.Secs(SCPInventoryPopup.Now() - this.m_scpCloseTime) + " s after Close, token set "
      + ToString(IsDefined(this.m_notificationToken)) + " (its callback closes the menu's popup notification)");
    SCPPickerGuard.Done(this);
    super.OnHidden();
  }

  private func BuildContent() -> Void {
    let selection = SCPSelectionService.Get();
    let content = InMenuPopupContent.Create();
    let container: wref<inkCompoundWidget>;
    let craftedWarningText: ref<inkText>;
    let gridPanel: ref<inkVerticalPanel>;
    let totalWidth: Float = this.GetGridTotalWidth();
    let halfWidth: Float = totalWidth * 0.5;

    // * SetTitle("") — нативний title bar прибрано, хедер будується вручну нижче
    content.SetTitle("");
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();
    container.SetFitToContent(true);

    // Row 1: назва мода (ліво) | назва зброї (право)
    let titleRow: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    titleRow.SetName(n"SCPTitleRow");
    titleRow.SetFitToContent(false);
    titleRow.SetSize(Vector2(totalWidth, 56.0));
    titleRow.SetMargin(inkMargin(0.0, 0.0, 0.0, 4.0));
    titleRow.Reparent(container);

    let titleLeftCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    titleLeftCol.SetName(n"SCPTitleLeft");
    titleLeftCol.SetFitToContent(false);
    titleLeftCol.SetSize(Vector2(halfWidth, 56.0));
    titleLeftCol.Reparent(titleRow);

    let modTitleText: ref<inkText> = new inkText();
    modTitleText.SetName(n"SCPModTitle");
    modTitleText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    modTitleText.SetFontStyle(n"Medium");
    modTitleText.SetFontSize(40);
    modTitleText.SetFitToContent(true);
    modTitleText.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
    // The header is the one place the two modes have to differ visibly, so the player can tell at a
    // glance whether they are about to re-skin the gun or the thing bolted to it.
    modTitleText.SetText(SCPLocalization.Text(this.m_scopeMode ? "popup.header_scope" : "popup.header_weapon"));
    modTitleText.Reparent(titleLeftCol);

    let titleRightCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    titleRightCol.SetName(n"SCPTitleRight");
    titleRightCol.SetFitToContent(false);
    titleRightCol.SetSize(Vector2(halfWidth, 56.0));
    titleRightCol.Reparent(titleRow);

    this.m_weaponNameText = new inkText();
    this.m_weaponNameText.SetName(n"SCPWeaponNameText");
    this.m_weaponNameText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_weaponNameText.SetFontStyle(n"Medium");
    this.m_weaponNameText.SetFontSize(46);
    this.m_weaponNameText.SetFitToContent(true);
    this.m_weaponNameText.SetHAlign(inkEHorizontalAlign.Right);
    // Scope mode names the SCOPE, not the gun it is on (Gary, 24 Sep: it said "DR5 Nova").
    if this.m_scopeMode {
      this.m_weaponNameText.SetText(SCPInventoryVariants.GetRecordDisplayName(this.m_scopeRecordId));
    } else {
      this.m_weaponNameText.SetText(IsDefined(selection) ? selection.GetDisplayName() : "");
    }
    this.m_weaponNameText.Reparent(titleRightCol);

    // Row 2: підказка (ліво) | технічний ID (право)
    let subtitleRow: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    subtitleRow.SetName(n"SCPSubtitleRow");
    subtitleRow.SetFitToContent(false);
    subtitleRow.SetSize(Vector2(totalWidth, 32.0));
    subtitleRow.SetMargin(inkMargin(0.0, 0.0, 0.0, 16.0));
    subtitleRow.Reparent(container);

    let subtitleLeftCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    subtitleLeftCol.SetName(n"SCPSubtitleLeft");
    subtitleLeftCol.SetFitToContent(false);
    subtitleLeftCol.SetSize(Vector2(halfWidth, 32.0));
    subtitleLeftCol.Reparent(subtitleRow);

    let hintText: ref<inkText> = new inkText();
    hintText.SetName(n"SCPHintText");
    hintText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    hintText.SetFontStyle(n"Regular");
    hintText.SetFontSize(22);
    hintText.SetFitToContent(true);
    hintText.SetTintColor(new HDRColor(0.6, 0.6, 0.6, 1.0));
    hintText.SetText(this.GetHintText(selection));
    hintText.Reparent(subtitleLeftCol);

    let subtitleRightCol: ref<inkVerticalPanel> = new inkVerticalPanel();
    subtitleRightCol.SetName(n"SCPSubtitleRight");
    subtitleRightCol.SetFitToContent(false);
    subtitleRightCol.SetSize(Vector2(halfWidth, 32.0));
    subtitleRightCol.Reparent(subtitleRow);

    let baseIdText: ref<inkText> = new inkText();
    baseIdText.SetName(n"SCPBaseIdText");
    baseIdText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    baseIdText.SetFontStyle(n"Regular");
    baseIdText.SetFontSize(22);
    baseIdText.SetFitToContent(true);
    baseIdText.SetHAlign(inkEHorizontalAlign.Right);
    baseIdText.SetTintColor(new HDRColor(0.55, 0.55, 0.55, 1.0));
    // Record id was debug information; players do not need it on screen.
    baseIdText.SetText("");
    baseIdText.Reparent(subtitleRightCol);

    if IsDefined(selection) && selection.IsCrafted() {
      craftedWarningText = new inkText();
      craftedWarningText.SetName(n"SCPCraftedWarningText");
      craftedWarningText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
      craftedWarningText.SetFontStyle(n"Medium");
      craftedWarningText.SetFontSize(26);
      craftedWarningText.SetFitToContent(true);
      craftedWarningText.SetMargin(inkMargin(0.0, 0.0, 0.0, 20.0));
      craftedWarningText.SetText(SCPLocalization.Text("popup.crafted_warning"));
      craftedWarningText.SetTintColor(new HDRColor(1.0, 0.84, 0.0, 1.0));
      craftedWarningText.Reparent(container);
    }

    // Fixed-size box: whatever the message, the popup keeps its shape.
    let statusBox: ref<inkCanvas> = new inkCanvas();
    statusBox.SetName(n"SCPStatusBox");
    statusBox.SetFitToContent(false);
    statusBox.SetSize(Vector2(totalWidth, this.GetStatusHeight()));
    statusBox.SetMargin(inkMargin(0.0, 0.0, 0.0, 10.0));
    statusBox.Reparent(container);

    this.m_statusText = new inkText();
    this.m_statusText.SetName(n"SCPStatusText");
    this.m_statusText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_statusText.SetFontStyle(n"Regular");
    this.m_statusText.SetFontSize(26);
    this.m_statusText.SetFitToContent(false);
    // Narrower than the box by the author line's room, which sits at the right end of this row.
    this.m_statusText.SetSize(Vector2(totalWidth - 260.0, this.GetStatusHeight()));
    this.m_statusText.SetWrapping(true, totalWidth - 260.0);
    this.m_statusText.SetVerticalAlignment(textVerticalAlignment.Center);
    this.m_statusText.SetText("");
    this.m_statusText.Reparent(statusBox);

    // "A Gramersssss Mod" moved here from the footer's left corner, which the Krausser bonus button now
    // uses (Gary, 29 Sep: right-aligned on the "Pick a look" line, its right edge under the gun's name).
    // 1.6.5 (9 Oct, s1sp's terms for keeping the mod up): a second line under it names s1sp as the original
    // creator. Both lines right-aligned in one stack, which keeps the old spot.
    let authorStack: ref<inkVerticalPanel> = new inkVerticalPanel();
    authorStack.SetName(n"SCPAuthorStack");
    authorStack.SetFitToContent(true);
    authorStack.SetAnchor(inkEAnchor.CenterRight);
    authorStack.SetAnchorPoint(Vector2(1.0, 0.5));
    // test4 sat too far right of the gun's name (Gary, 29 Sep); pulled in. A guess - adjust from a screenshot.
    // (1.5.0 test10/11 had a "Buy me a coffee" cup here - Gary wants donations on the Nexus page ONLY, 2 Oct.)
    authorStack.SetMargin(inkMargin(0.0, 0.0, 14.0, 0.0));
    authorStack.Reparent(statusBox);

    let authorText: ref<inkText> = new inkText();
    authorText.SetName(n"SCPAuthorText");
    authorText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    authorText.SetFontStyle(n"Medium");
    authorText.SetFontSize(22);
    authorText.SetFitToContent(true);
    authorText.SetTintColor(new HDRColor(0.65, 0.65, 0.65, 1.0));
    authorText.SetText(SCPLocalization.Text("popup.author"));
    authorText.SetHAlign(inkEHorizontalAlign.Right);
    authorText.Reparent(authorStack);

    let originalText: ref<inkText> = new inkText();
    originalText.SetName(n"SCPOriginalAuthorText");
    originalText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    // same size, weight and colour as the line above (Gary, 9 Oct: a smaller credit "is kinda a bad look")
    originalText.SetFontStyle(n"Medium");
    originalText.SetFontSize(22);
    originalText.SetFitToContent(true);
    originalText.SetTintColor(new HDRColor(0.65, 0.65, 0.65, 1.0));
    originalText.SetText(SCPLocalization.Text("popup.author_original"));
    originalText.SetHAlign(inkEHorizontalAlign.Right);
    originalText.Reparent(authorStack);

    let headerSeparator: ref<inkRectangle> = new inkRectangle();
    headerSeparator.SetName(n"SCPHeaderSeparator");
    headerSeparator.SetFitToContent(false);
    headerSeparator.SetSize(Vector2(totalWidth, 2.0));
    headerSeparator.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    headerSeparator.SetMargin(inkMargin(0.0, 0.0, 0.0, 16.0));
    headerSeparator.Reparent(container);

    // 1.7.8-cwc-test1: the tab strip, only when this gun's looks come from more than one source
    if this.HasTabs() {
      this.BuildTabStrip(container);
    }

    gridPanel = new inkVerticalPanel();
    gridPanel.SetName(n"SCPGridPanel");
    gridPanel.SetFitToContent(true);
    gridPanel.Reparent(container);

    this.BuildVariantGrid(gridPanel, selection);
    // reopened after the Krausser bonus swap: say what changed (and drop the flag so it never fires twice)
    let reopenKey: String = IsDefined(selection) ? selection.TakeReopenStatus() : "";
    if StrLen(reopenKey) > 0 {
      if SCPHiddenSights.IsWarningNote(reopenKey) {
        this.SetStatusWarning(SCPLocalization.Text(reopenKey));     // 1.7.7-test5: a line the player must not miss
        SCPExtras.Log("built-in sight note shown (picker reopened): " + reopenKey);
      } else {
        this.SetStatusText(SCPLocalization.Text(reopenKey));
      }
    }
    if StrLen(this.m_statusText.GetText()) == 0 {
      this.SetStatusText(this.TabStatus());
    }
    this.BuildFooter(container);
  }

  // * кнопки будуються один раз, RefreshGridPage() лише оновлює їх вміст
  private func LoadVariants() -> Void {
    this.LoadAllLooks();
    this.m_everyLook = this.m_allVariants;
    ArrayClear(this.m_tabs);
    this.m_tab = 0;
    this.m_tabFocus = false;
    if !this.m_scopeMode {
      this.BuildTabs();
    }
  }

  private func LoadAllLooks() -> Void {
    let selection = SCPSelectionService.Get();
    let i: Int32 = 0;

    ArrayClear(this.m_allVariants);
    this.m_thumbMode = false;

    if this.m_scopeMode {
      this.LoadScopeVariants();
      return;
    }

    if !IsDefined(selection) || !selection.HasSelection() || !selection.IsSupported() {
      return;
    }

    if selection.IsIconic() {
      // 1.7.5-test8: a Give 'Em Guns gun in one of our looks: "Original" = the GEG copy it was (as RESTORE DEFAULT)
      this.m_allVariants = SCPModdedLooks.WithGegOriginal(selection.GetItemId(), selection.GetBaseId(),
        SCPInventoryVariants.GetIconicVariants(selection.GetBaseId()));
    } else {
      // 1.7.6-test4: a Shigure with the Krausser bonus: its own looks, each on its Krausser twin
      this.m_allVariants = SCPInventoryVariants.WithKrausserLineCells(selection.GetBaseId(),
        SCPInventoryVariants.GetVariants(selection.GetBaseId()));
    }

    // A quest gun that keeps its look, or a gun with no other look: just its own look, so nothing can be swapped,
    // and the upgrade rows below do the work.
    this.m_upgradesOnly = SCPExtras.UpgradesOnlyPicker(selection.GetItemId(), selection.HasVariantOptions());
    if this.m_upgradesOnly {
      ArrayClear(this.m_allVariants);
      ArrayPush(this.m_allVariants, SCPVariantOption.Create(selection.GetBaseId(), "Original", 0));
      // Always the picture layout (1.6.5-test2, Gary 8 Oct: Malorian / La Chingona Dorada opened in the 3-column text
      // layout, narrower than the ATTACHMENTS row, which stuck out of the window). The one cell shows the game's own
      // inventory picture when we have no render (ApplyGameIcon).
      this.m_thumbMode = true;
      return;
    }

    // 1.6.6-test5: always the picture layout for weapons (Sir John Phallustiff opened in the 3-column text layout,
    // narrower than the upgrade rows, which stuck out of the window - Gary, 26 Oct). A look with no render of ours
    // shows the game's own inventory picture (ApplyGameIcon); only a "(random)" look falls back to a text cell.
    this.m_thumbMode = true;
  }

  // The scope's looks, straight out of the generated catalogue - no TweakDB scan, because unlike
  // the weapon side we know the whole set at build time.
  //
  // Pictures (24 Sep): every scope look now has a render of its own in SkinChangerPlus_ScopeThumbs.archive,
  // reached through the same scpSkinIconPart flat the guns use (atlas numbers 1000+, see
  // SkinIconResolver.AtlasPath). If that archive or the flats are missing, this falls back to text cells.
  private func LoadScopeVariants() -> Void {
    // Asks for a count and then one look at a time. The catalogue used to hand back an array and
    // the array arrived empty every time, which is what kept the button hidden through four builds -
    // see the comment on SCPScopeCatalogue.LookCountFor.
    let count: Int32 = SCPScopeCatalogue.LookCountFor(this.m_scopeRecordId);
    let tag: String;
    let pinnedId: String;
    let i: Int32 = 0;

    while i < count {
      tag = SCPScopeCatalogue.LookAt(this.m_scopeRecordId, i);
      if StrLen(tag) > 0 {
        pinnedId = SCPScopeCatalogue.PinnedIdFor(this.m_scopeRecordId, tag);
        ArrayPush(this.m_allVariants, SCPVariantOption.Create(pinnedId, SCPScopeCatalogue.LookLabel(tag), 0));
        if SCPIconResolver.HasCustomIcon(TDBID.Create(pinnedId)) {
          this.m_thumbMode = true;
        }
      }
      i += 1;
    }
  }

  // ---- 1.7.8-cwc-test1 PICKER TABS ----------------------------------------------------------------------------------

  // Sort the gun's looks into tabs. With one source there is no strip and the picker is exactly as before.
  private func BuildTabs() -> Void {
    let selection = SCPSelectionService.Get();
    let game: ref<SCPPickerTab> = SCPPickerTab.Create("game", SCPLocalization.Text("popup.tab_game"));
    let tab: ref<SCPPickerTab>;
    let presets: array<ref<SCPColourPreset>>;
    let pack: String;
    let want: String;
    let current: String;
    let pick: Int32 = -1;
    let i: Int32;
    let memory: ref<SCPPickerTabMemory> = SCPPickerTabMemory.Get();
    ArrayPush(this.m_tabs, game);
    for look in this.m_everyLook {
      pack = SCPPickerTab.PackOf(look.id);
      if StrLen(pack) == 0 {
        ArrayPush(game.looks, look);
      } else {
        tab = this.TabByKey("pack:" + pack);
        if !IsDefined(tab) {
          tab = SCPPickerTab.Create("pack:" + pack, StrUpper(pack));
          ArrayPush(this.m_tabs, tab);
        }
        ArrayPush(tab.looks, look);
      }
    }
    // COLOURS (PREVIEW / WIP): Custom Weapon Colours presets saved for this gun's model - only when CWC answers
    if IsDefined(selection) && selection.HasSelection() && ArraySize(this.m_everyLook) > 0 {
      presets = SCPColourPresets.ForGun(selection.GetItemId(), selection.GetBaseId());
      if ArraySize(presets) > 0 {
        tab = SCPPickerTab.Create("colours", SCPLocalization.Text("popup.tab_colours"));
        for p in presets {
          ArrayPush(tab.looks, this.ColourCell(p));
        }
        ArrayPush(this.m_tabs, tab);
      }
    }
    if ArraySize(game.looks) == 0 {
      ArrayErase(this.m_tabs, 0);     // every look came from packs
    }
    if ArraySize(this.m_tabs) <= 1 {
      ArrayClear(this.m_tabs);
      return;
    }
    this.m_layoutCount = 0;
    for t in this.m_tabs {
      this.m_layoutCount = Max(this.m_layoutCount, ArraySize(t.looks));
    }
    // the tab last used on this gun model (this session), else the one holding the look the gun wears, else the first
    want = IsDefined(memory) ? memory.Recall(this.TabMemoryKey()) : "";
    current = IsDefined(selection) ? selection.GetCurrentVariantId() : "";
    i = 0;
    while i < ArraySize(this.m_tabs) {
      if StrLen(want) > 0 && Equals(this.m_tabs[i].key, want) {
        pick = i;
      }
      i += 1;
    }
    i = 0;
    while pick < 0 && i < ArraySize(this.m_tabs) {
      if this.m_tabs[i].Holds(current) {
        pick = i;
      }
      i += 1;
    }
    this.m_tab = Max(pick, 0);
    this.m_allVariants = this.m_tabs[this.m_tab].looks;
    SCPPickerLog.Line(this.m_scpGen, "tabs: " + this.TabSummary() + " - opened on " + this.m_tabs[this.m_tab].key
      + (StrLen(want) > 0 ? " (remembered " + want + ")" : ""));
  }

  private func TabByKey(key: String) -> ref<SCPPickerTab> {
    for t in this.m_tabs {
      if Equals(t.key, key) {
        return t;
      }
    }
    return null;
  }

  private func TabSummary() -> String {
    let text: String = "";
    for t in this.m_tabs {
      text += (StrLen(text) > 0 ? ", " : "") + t.key + " " + ToString(ArraySize(t.looks));
    }
    return text;
  }

  // per gun model: every Overture shares one memory, an iconic its own
  private func TabMemoryKey() -> String {
    let selection = SCPSelectionService.Get();
    if !IsDefined(selection) {
      return "";
    }
    return selection.GetModelLabel() + (selection.IsIconic() ? "|iconic" : "") + (this.m_upgradesOnly ? "|" + selection.GetBaseId() : "");
  }

  private func TabText(index: Int32) -> String {
    return this.m_tabs[index].label + " (" + ToString(ArraySize(this.m_tabs[index].looks)) + ")";
  }

  // A COLOURS cell: the preset's name, the picture of its base style, a stripe per colour. Never a real look.
  private func ColourCell(preset: ref<SCPColourPreset>) -> ref<SCPVariantOption> {
    let cell: ref<SCPVariantOption> = SCPVariantOption.Create("SCPColourPreset:" + preset.name, preset.name, 0);
    cell.isColourPreset = true;
    cell.presetName = preset.name;
    cell.presetStyle = preset.style;
    cell.presetColors = preset.colors;
    cell.presetMaterial = preset.material;
    // 1.7.9-test5 (Gary): always the gun's own Default picture, tinted to the preset's main colour
    cell.pictureId = this.PictureForStyle("Default");
    return cell;
  }

  // CWC names base styles "Default", "Military1", "Neon2"...; our cells say "Military 1". Same letters and digits =
  // same look. "Default" also matches "Original" (iconics). No match: the look the gun wears, else the first look.
  private func PictureForStyle(style: String) -> String {
    let selection = SCPSelectionService.Get();
    let want: String = SCPInventoryPopup.StyleKey(style);
    let key: String;
    let current: String = IsDefined(selection) ? selection.GetCurrentVariantId() : "";
    let fallback: String = "";
    for look in this.m_everyLook {
      key = SCPInventoryPopup.StyleKey(look.label);
      if StrLen(want) > 0 && (Equals(key, want) || (Equals(want, "default") && Equals(key, "original"))) {
        return look.id;
      }
      if Equals(look.id, current) || StrLen(fallback) == 0 {
        fallback = look.id;
      }
    }
    return fallback;
  }

  // lower case, letters and digits only: "Military 1" / "Military1" / "military_1" -> "military1"
  private static func StyleKey(text: String) -> String {
    let low: String = StrLower(text);
    let out: String = "";
    let c: String;
    let i: Int32 = 0;
    while i < StrLen(low) {
      c = StrMid(low, i, 1);
      if StrContains("abcdefghijklmnopqrstuvwxyz0123456789", c) {
        out += c;
      }
      i += 1;
    }
    return out;
  }

  // The strip between the header line and the grid: one button per tab, a cyan bar under the open one (as under the
  // look the gun wears), a white bar over it while the D-pad / arrow keys are on the strip (as over a focused cell).
  private func BuildTabStrip(container: wref<inkCompoundWidget>) -> Void {
    let row: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    let width: Float = 300.0;
    let i: Int32 = 0;
    row.SetName(n"SCPTabStrip");
    row.SetFitToContent(true);
    row.SetChildMargin(inkMargin(0.0, 0.0, 14.0, 0.0));
    row.SetMargin(inkMargin(0.0, 0.0, 0.0, 14.0));
    row.Reparent(container);
    while i < ArraySize(this.m_tabs) {
      let col: ref<inkVerticalPanel> = new inkVerticalPanel();
      col.SetName(n"SCPTabCell");
      col.SetFitToContent(true);
      col.SetChildMargin(inkMargin(0.0, 0.0, 0.0, 2.0));
      col.Reparent(row);

      let focusBar: ref<inkRectangle> = new inkRectangle();
      focusBar.SetName(n"SCPTabFocus");
      focusBar.SetFitToContent(false);
      focusBar.SetSize(Vector2(width, 3.0));
      focusBar.SetTintColor(new HDRColor(1.0, 1.0, 1.0, 1.0));
      focusBar.SetVisible(false);
      focusBar.Reparent(col);
      ArrayPush(this.m_tabFocusBars, focusBar);

      let button: ref<SimpleButton> = SimpleButton.Create();
      button.SetName(StringToName("SCPTabButton" + ToString(i)));
      button.SetText(this.TabText(i));
      button.SetWidth(width);
      button.GetRootWidget().SetSize(Vector2(width, 52.0));
      this.SetButtonFontSize(button, 26);
      button.RegisterToCallback(n"OnBtnClick", this, n"OnTabClick");
      button.Reparent(col, this.GetGameController());
      this.TrackHover(button);
      ArrayPush(this.m_tabButtons, button);

      let activeBar: ref<inkRectangle> = new inkRectangle();
      activeBar.SetName(n"SCPTabActive");
      activeBar.SetFitToContent(false);
      activeBar.SetSize(Vector2(width, 3.0));
      activeBar.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
      activeBar.SetVisible(false);
      activeBar.Reparent(col);
      ArrayPush(this.m_tabActiveBars, activeBar);
      i += 1;
    }
    this.RefreshTabStrip();
  }

  private func RefreshTabStrip() -> Void {
    let i: Int32 = 0;
    while i < ArraySize(this.m_tabButtons) {
      if i < ArraySize(this.m_tabActiveBars) {
        this.m_tabActiveBars[i].SetVisible(i == this.m_tab);
      }
      if i < ArraySize(this.m_tabFocusBars) {
        this.m_tabFocusBars[i].SetVisible(this.m_tabFocus && i == this.m_tab);
      }
      i += 1;
    }
  }

  protected cb func OnTabClick(widget: wref<inkWidget>) {
    let i: Int32 = 0;
    while i < ArraySize(this.m_tabButtons) {
      if this.IsWidgetWithinButton(widget, this.m_tabButtons[i]) {
        this.SwitchTab(i);
        return;
      }
      i += 1;
    }
  }

  // Cross / select with the cursor on a tab (PressHoveredButton): -1 = not on one.
  private func HoveredTab(name: CName) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_tabButtons) {
      if Equals(this.m_tabButtons[i].GetRootWidget().GetName(), name) {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // Same grid, other cells: page 1, nothing picked, focus on the first cell. A click arrives twice (the button's own +
  // the popup's "select"); the second is the same tab, so it does nothing.
  private func SwitchTab(index: Int32) -> Void {
    let memory: ref<SCPPickerTabMemory> = SCPPickerTabMemory.Get();
    if !this.HasTabs() || index < 0 || index >= ArraySize(this.m_tabs) || index == this.m_tab || this.m_scpClosing {
      return;
    }
    this.m_tab = index;
    this.m_allVariants = this.m_tabs[index].looks;
    this.m_currentPage = 0;
    this.m_selectedIndex = -1;
    this.m_focusSlot = 0;
    this.m_pageCount = (ArraySize(this.m_allVariants) - 1) / this.GetPageSize() + 1;
    if IsDefined(memory) {
      memory.Remember(this.TabMemoryKey(), this.m_tabs[index].key);
    }
    this.RefreshTabStrip();
    this.RefreshGridPage();
    this.SetStatusText(this.TabStatus());
    SCPPickerLog.Line(this.m_scpGen, "tab -> " + this.m_tabs[index].key + " (" + ToString(ArraySize(this.m_allVariants)) + " cells, "
      + ToString(this.m_pageCount) + " page(s))");
  }

  private func OnColoursTab() -> Bool {
    return this.HasTabs() && this.m_tab < ArraySize(this.m_tabs) && Equals(this.m_tabs[this.m_tab].key, "colours");
  }

  private func TabStatus() -> String {
    if this.OnColoursTab() {
      return SCPLocalization.Text(SCPColourPresets.CanApply() ? "status.colours_tab_apply" : "status.colours_tab");
    }
    return this.GetDefaultStatus();
  }

  // 1.7.9-test7 COLOURS tab APPLY: Lua paints the gun through Custom Weapon Colours' own functions (cwc_paint.lua) and
  // keeps the old paint as an UNDO SKIN step. Without those functions: the old note (apply it in CWC's FINISH editor).
  private func ApplyColourPreset(cell: ref<SCPVariantOption>) -> Void {
    let selection = SCPSelectionService.Get();
    if !SCPColourPresets.CanApply() {
      this.SetStatusText(SCPLocalization.Text1("status.colours_apply_note", "preset", cell.presetName));
      return;
    }
    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("popup.empty_select_weapon"));
      return;
    }
    if SCPCommandBridge.QueueColourPreset(selection.GetItemKey(), selection.GetBaseId(), cell.presetName) {
      this.m_commandQueued = true;
      this.CloseBy("APPLY (colour preset)");
    } else {
      this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
    }
  }

  private func IsColourCell(index: Int32) -> Bool {
    return index >= 0 && index < ArraySize(this.m_allVariants) && this.m_allVariants[index].isColourPreset;
  }

  // PREVIEW / WIP: a preset is applied in Custom Weapon Colours' own editor (its next build changes how; SCP does not
  // call it). The cell only says so.
  // 1.7.9-test7: when CWC's functions are there, APPLY paints the gun (Lua cwc_paint.lua) - the note says so instead.
  private func ColourCellNote(index: Int32) -> Void {
    this.SetStatusText(SCPLocalization.Text1(SCPColourPresets.CanApply() ? "status.colours_selected" : "status.colours_apply_note",
      "preset", this.m_allVariants[index].presetName));
  }

  // The colour stripes of one cell: hidden, or one per colour of the preset (at most 8).
  private func ShowStripes(slot: Int32, colors: array<Float>) -> Void {
    let panel: ref<inkHorizontalPanel>;
    let count: Int32 = Min(ArraySize(colors) / 3, 8);
    let width: Float;
    let i: Int32 = 0;
    let rect: ref<inkRectangle>;
    if slot < 0 || slot >= ArraySize(this.m_cellStripes) {
      return;
    }
    panel = this.m_cellStripes[slot];
    panel.SetVisible(count > 0);
    if count <= 0 {
      return;
    }
    width = 22.0;     // 1.7.9-test5: colour chips (squares), not stripes across the cell
    while i < panel.GetNumChildren() {
      rect = panel.GetWidgetByIndex(i) as inkRectangle;
      if IsDefined(rect) {
        if i < count {
          rect.SetSize(Vector2(width, width));
          rect.SetTintColor(new HDRColor(ClampF(colors[i * 3], 0.0, 1.0), ClampF(colors[i * 3 + 1], 0.0, 1.0), ClampF(colors[i * 3 + 2], 0.0, 1.0), 1.0));
          rect.SetVisible(true);
        } else {
          rect.SetVisible(false);
        }
      }
      i += 1;
    }
  }

  // A COLOURS cell: the base style's picture (ours, else the game's inventory picture), the preset name under it, its
  // colours as stripes. No highlight, no iconic background.
  private func FillColourCell(slot: Int32, cell: ref<SCPVariantOption>) -> Void {
    let picture: Bool = false;
    let image: ref<inkImage>;
    if slot < ArraySize(this.m_cellIcons) && StrLen(cell.pictureId) > 0 {
      image = this.m_cellIcons[slot];
      if !this.m_scopeMode && this.ApplyNativeGameIcon(cell.pictureId, image) {
        image.SetFitToContent(true);
        image.SetScale(Vector2(0.9, 0.9));
        picture = true;
      } else {
        if SCPIconResolver.ApplyCustomIcon(TDBID.Create(cell.pictureId), image) {
          image.SetFitToContent(false);
          image.SetSize(Vector2(this.GetButtonWidth() - 12.0, (this.GetButtonWidth() - 12.0) * this.GetIconAspect()));
          image.SetScale(Vector2(1.0, 1.0));
          picture = true;
        } else {
          if this.ApplyGameIcon(cell.pictureId, image) {
            image.SetFitToContent(true);
            image.SetScale(Vector2(0.9, 0.9));
            picture = true;
          }
        }
      }
      image.SetVisible(picture);
    }
    if picture {
      this.m_cellButtons[slot].SetText("");
      this.m_cellLabels[slot].SetText(cell.presetName);
    } else {
      this.m_cellButtons[slot].SetText(cell.presetName);
      this.m_cellLabels[slot].SetText("");
    }
    this.m_cellButtons[slot].SetDisabled(false);
    if slot < ArraySize(this.m_cellHighlights) {
      // 1.7.9-test7: a preset picked for APPLY gets the same amber frame as a picked look
      let picked: Bool = this.m_selectedIndex >= 0 && this.m_selectedIndex < ArraySize(this.m_allVariants)
        && this.m_allVariants[this.m_selectedIndex] == cell;
      this.m_cellHighlights[slot].SetVisible(picked);
      this.m_cellHighlights[slot].SetTintColor(new HDRColor(1.0, 0.68, 0.0, 1.0));
    }
    if slot < ArraySize(this.m_cellIconicBacks) {
      this.m_cellIconicBacks[slot].SetVisible(false);
    }
    this.ShowStripes(slot, cell.presetColors);
    // 1.7.9-test5: the picture takes the preset's main colour (first colour slot, brightened so its hue shows on a
    // dark render), and a badge names a metal material
    if picture && ArraySize(cell.presetColors) >= 3 {
      image.SetTintColor(SCPInventoryPopup.ChipTint(cell.presetColors[0], cell.presetColors[1], cell.presetColors[2]));
    }
    if slot < ArraySize(this.m_cellBadges) {
      if Equals(cell.presetMaterial, "gold") {
        this.m_cellBadges[slot].SetText(SCPLocalization.Text("popup.badge_gold"));
        this.m_cellBadges[slot].SetVisible(true);
      } else {
        if Equals(cell.presetMaterial, "metal") {
          this.m_cellBadges[slot].SetText(SCPLocalization.Text("popup.badge_metal"));
          this.m_cellBadges[slot].SetVisible(true);
        }
      }
    }
  }

  // The tint for a preset's picture: its colour scaled so the brightest channel is 1 (a multiply tint only
  // darkens, so the hue has to be at full strength to show on our renders).
  public static func ChipTint(r: Float, g: Float, b: Float) -> HDRColor {
    let top: Float = MaxF(MaxF(r, g), b);
    if top <= 0.01 {
      return new HDRColor(1.0, 1.0, 1.0, 1.0);
    }
    return new HDRColor(ClampF(r / top, 0.0, 1.0), ClampF(g / top, 0.0, 1.0), ClampF(b / top, 0.0, 1.0), 1.0);
  }

  // Every cell pass starts here: no stripes, no badge, the picture back to its own colours (a COLOURS cell tints it).
  private func HideStripes(slot: Int32) -> Void {
    if slot >= 0 && slot < ArraySize(this.m_cellStripes) {
      this.m_cellStripes[slot].SetVisible(false);
    }
    if slot >= 0 && slot < ArraySize(this.m_cellBadges) {
      this.m_cellBadges[slot].SetVisible(false);
    }
    if slot >= 0 && slot < ArraySize(this.m_cellIcons) {
      this.m_cellIcons[slot].SetTintColor(new HDRColor(1.0, 1.0, 1.0, 1.0));
    }
  }

  private func HasColoursTab() -> Bool {
    return IsDefined(this.TabByKey("colours"));
  }

  private func BuildVariantGrid(gridPanel: ref<inkVerticalPanel>, selection: ref<SCPSelectionService>) -> Void {
    let pageSize = this.GetPageSize();
    let columns = this.GetGridColumns();
    let rows = pageSize / columns;
    let buttonWidth = this.GetButtonWidth();
    let buttonHeight = this.GetButtonHeight();
    let spacing = this.GetCellSpacing();
    let row: Int32 = 0;
    let col: Int32 = 0;
    let rowPanel: ref<inkHorizontalPanel>;
    let cellPanel: ref<inkVerticalPanel>;
    let button: ref<SimpleButton>;
    let cellLabel: ref<inkText>;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.ShowEmptyGridMessage(gridPanel, SCPLocalization.Text("popup.empty_select_weapon"));
      return;
    }

    // Whether the GUN has skins says nothing about its SCOPE. Build 27: Gary's Nekomata (no gun skins on
    // offer) opened the scope picker on "No skin family found for this weapon", page 1 / 0, although
    // its Prospecta has looks. The gun checks below are for the gun picker only.
    if !this.m_scopeMode && !selection.IsSupported() {
      this.ShowEmptyGridMessage(gridPanel, SCPLocalization.Text("popup.empty_no_family"));
      return;
    }

    // m_allVariants was filled by LoadVariants() before the layout was built.
    if ArraySize(this.m_allVariants) == 0 {
      if !this.m_scopeMode && selection.IsIconic() {
        this.ShowEmptyGridMessage(gridPanel, SCPLocalization.Text("popup.iconic_unsupported"));
        return;
      } else {
        this.ShowEmptyGridMessage(gridPanel, SCPLocalization.Text("popup.empty_no_targets"));
        return;
      }
    }
    this.m_pageCount = (ArraySize(this.m_allVariants) - 1) / pageSize + 1;

    // An iconic keeps its stats and ability in every look; say so, and what "Original" is.
    if !this.m_scopeMode && selection.IsIconic() && !this.m_upgradesOnly && !this.OnColoursTab() {
      this.SetStatusText(SCPLocalization.Text("status.default_iconic"));
    }

    while row < rows {
      rowPanel = new inkHorizontalPanel();
      rowPanel.SetName(n"SCPGridRow");
      rowPanel.SetFitToContent(true);
      rowPanel.SetChildMargin(inkMargin(0.0, 0.0, spacing, spacing));
      rowPanel.Reparent(gridPanel);

      col = 0;
      while col < columns {
        cellPanel = new inkVerticalPanel();
        cellPanel.SetName(n"SCPGridCell");
        cellPanel.SetFitToContent(true);
        cellPanel.SetChildMargin(inkMargin(0.0, 0.0, 0.0, 2.0));
        cellPanel.Reparent(rowPanel);
        ArrayPush(this.m_cellPanels, cellPanel);

        let focusBar: ref<inkRectangle> = new inkRectangle();
        focusBar.SetName(n"SCPCellFocus");
        focusBar.SetFitToContent(false);
        focusBar.SetSize(Vector2(buttonWidth, 3.0));
        focusBar.SetTintColor(new HDRColor(1.0, 1.0, 1.0, 1.0));
        focusBar.SetVisible(false);
        focusBar.Reparent(cellPanel);
        ArrayPush(this.m_cellFocusBars, focusBar);

        button = SimpleButton.Create();
        button.SetName(n"SCPGridCellButton");
        button.SetText("");
        this.SetButtonFontSize(button, 28);
        button.SetWidth(buttonWidth);
        button.GetRootWidget().SetSize(Vector2(buttonWidth, buttonHeight));
        button.RegisterToCallback(n"OnBtnClick", this, n"OnVariantButtonClick");
        button.GetRootWidget().RegisterToCallback(n"OnHoverOver", this, n"OnCellHoverOver");
        button.Reparent(cellPanel, this.GetGameController());
        ArrayPush(this.m_cellButtons, button);

        // The game's own iconic background (Gary, 1 Oct 2026: "match the actual iconic background"): the same
        // image, part and tint as the inventory's weapon tile (slots.inkwidget, weaponDisplay > backgroundIconic).
        // Just above the button's "bg" (child 0), under its hover fill, frame, label and our picture.
        let iconicBack: ref<inkImage> = new inkImage();
        iconicBack.SetName(n"SCPCellIconicBack");
        iconicBack.SetAtlasResource(r"base\\gameplay\\gui\\fullscreen\\inventory\\atlas_inventory.inkatlas");
        iconicBack.SetTexturePart(n"texture_2slot_iconic");
        iconicBack.SetTintColor(new HDRColor(1.1192, 0.8441, 0.2565, 1.0));
        iconicBack.SetFitToContent(false);
        iconicBack.SetAnchor(inkEAnchor.Fill);
        iconicBack.SetSize(Vector2(buttonWidth, buttonHeight));
        iconicBack.SetVisible(false);
        let backRoot = button.GetRootWidget() as inkCompoundWidget;
        if IsDefined(backRoot) {
          iconicBack.Reparent(backRoot);
          backRoot.ReorderChild(iconicBack, 1);
        }
        ArrayPush(this.m_cellIconicBacks, iconicBack);

        // * іконка додається в root widget SimpleButton щоб рендеритись всередині кнопки
        let cellIcon: ref<inkImage> = new inkImage();
        cellIcon.SetName(n"SCPCellIcon");
        cellIcon.SetFitToContent(false);
        // 388 x 150 keeps the renders' 496:192 shape (318 x 238, 4:3, for scopes), so nothing is stretched.
        cellIcon.SetSize(Vector2(buttonWidth - 12.0, (buttonWidth - 12.0) * this.GetIconAspect()));
        cellIcon.SetHAlign(inkEHorizontalAlign.Center);
        cellIcon.SetVAlign(inkEVerticalAlign.Center);
        // 1.6.6-test5: anchored to the cell's centre. The button root is a canvas, where HAlign/VAlign do nothing,
        // so the game's own pictures (drawn at their own size) sat in the top-left corner (Tinker Bell, Cottonmouth).
        // Our renders fill the cell, so they land where they did (6, 5).
        cellIcon.SetAnchor(inkEAnchor.Centered);
        cellIcon.SetAnchorPoint(Vector2(0.5, 0.5));
        cellIcon.SetVisible(false);
        let btnRoot = button.GetRootWidget() as inkCompoundWidget;
        if IsDefined(btnRoot) {
          cellIcon.Reparent(btnRoot);
        }
        ArrayPush(this.m_cellIcons, cellIcon);

        // 1.7.8-cwc-test1 COLOURS tab: a row of colour stripes along the bottom of the picture (hidden on look cells)
        if this.HasColoursTab() && IsDefined(btnRoot) {
          let stripes: ref<inkHorizontalPanel> = new inkHorizontalPanel();
          stripes.SetName(n"SCPCellStripes");
          stripes.SetFitToContent(true);
          stripes.SetAnchor(inkEAnchor.BottomCenter);
          stripes.SetAnchorPoint(Vector2(0.5, 1.0));
          stripes.SetMargin(inkMargin(0.0, 0.0, 0.0, 10.0));
          stripes.SetChildMargin(inkMargin(0.0, 0.0, 4.0, 0.0));
          let s: Int32 = 0;
          while s < 8 {
            let stripe: ref<inkRectangle> = new inkRectangle();
            stripe.SetName(n"SCPCellStripe");
            stripe.SetFitToContent(false);
            stripe.SetSize(Vector2(20.0, 12.0));
            stripe.SetAffectsLayoutWhenHidden(false);    // unused stripes take no room, so the used ones stay centred
            stripe.SetVisible(false);
            stripe.Reparent(stripes);
            s += 1;
          }
          stripes.SetVisible(false);
          stripes.Reparent(btnRoot);
          ArrayPush(this.m_cellStripes, stripes);

          // 1.7.9-test5: "Gold" / "Metal" badge, top right of the picture
          let badge: ref<inkText> = new inkText();
          badge.SetName(n"SCPCellBadge");
          badge.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
          badge.SetFontStyle(n"Medium");
          badge.SetFontSize(26);
          badge.SetTintColor(new HDRColor(1.0, 0.82, 0.35, 1.0));
          badge.SetAnchor(inkEAnchor.TopRight);
          badge.SetAnchorPoint(Vector2(1.0, 0.0));
          badge.SetMargin(inkMargin(0.0, 8.0, 12.0, 0.0));
          badge.SetVisible(false);
          badge.Reparent(btnRoot);
          ArrayPush(this.m_cellBadges, badge);
        }

        let highlight: ref<inkRectangle> = new inkRectangle();
        highlight.SetName(n"SCPCellHighlight");
        highlight.SetFitToContent(false);
        highlight.SetSize(Vector2(buttonWidth, 3.0));
        highlight.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
        highlight.SetVisible(false);
        highlight.Reparent(cellPanel);
        ArrayPush(this.m_cellHighlights, highlight);

        cellLabel = new inkText();
        cellLabel.SetName(n"SCPGridCellLabel");
        cellLabel.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
        cellLabel.SetFontStyle(n"Regular");
        cellLabel.SetFontSize(28);
        cellLabel.SetFitToContent(true);
        cellLabel.SetText("");
        // Text mode: not parented - the label lives inside the button, and an empty
        // text widget here would still take a line of height under every cell.
        // Picture mode: the name sits under the picture.
        if this.m_thumbMode {
          cellLabel.SetFontSize(24);
          cellLabel.SetFitToContent(false);
          cellLabel.SetSize(Vector2(buttonWidth, 30.0));
          cellLabel.SetHorizontalAlignment(textHorizontalAlignment.Center);
          cellLabel.SetOverflowPolicy(textOverflowPolicy.DotsEnd);
          cellLabel.Reparent(cellPanel);
        }
        ArrayPush(this.m_cellLabels, cellLabel);

        col += 1;
      }

      row += 1;
    }

    this.RefreshGridPage();
  }

  private func ShowEmptyGridMessage(gridPanel: ref<inkVerticalPanel>, text: String) -> Void {
    let emptyText = this.CreateInfoText(text);
    emptyText.Reparent(gridPanel);
    this.m_pageCount = 0;
  }

  private func RefreshGridPage() -> Void {
    let selection = SCPSelectionService.Get();
    let pageSize = this.GetPageSize();
    let startIndex = this.m_currentPage * pageSize;
    let slot: Int32 = 0;
    let variantIndex: Int32;
    let label: String;

    while slot < ArraySize(this.m_cellButtons) {
      variantIndex = startIndex + slot;

      // 1.7.8-cwc-test1 COLOURS tab cell (PREVIEW): drawn on its own, never "current" or "picked"
      // (no "continue" in redscript: the look branch skips a colour cell, which is drawn at the end of this loop pass)
      let colourCell: Bool = this.IsColourCell(variantIndex);
      this.HideStripes(slot);

      if !colourCell && variantIndex < ArraySize(this.m_allVariants) {
        let isCurrent = IsDefined(selection) && StrCmp(this.m_allVariants[variantIndex].id, selection.GetCurrentVariantId()) == 0;
        label = SCPLocalization.LookLabel(this.m_allVariants[variantIndex].label);
        if isCurrent && selection.IsCrafted() {
          label = label + SCPLocalization.Text("popup.suffix_crafted_base");
        }
        if this.m_thumbMode {
          // Looks with no thumbnail (the "(random)" ones, which have no pinned record)
          // would leave an empty box, so those cells fall back to text like the 3x3 mode.
          let hasPicture: Bool = SCPIconResolver.HasCustomIcon(TDBID.Create(this.m_allVariants[variantIndex].id));
          if !hasPicture && this.CanUseGameIcon(variantIndex) && slot < ArraySize(this.m_cellIcons) {
            hasPicture = this.ApplyGameIcon(this.m_allVariants[variantIndex].id, this.m_cellIcons[slot]);
          }
          if hasPicture {
            this.m_cellButtons[slot].SetText("");
            this.m_cellLabels[slot].SetText(label);
          } else {
            this.m_cellButtons[slot].SetText(label);
            this.m_cellLabels[slot].SetText("");
          }
        } else {
          this.m_cellButtons[slot].SetText(label);
          this.m_cellLabels[slot].SetText("");
        }
        this.m_cellButtons[slot].SetDisabled(false);
        if slot < ArraySize(this.m_cellHighlights) {
          let isPicked = variantIndex == this.m_selectedIndex;
          this.m_cellHighlights[slot].SetVisible(isCurrent || isPicked);
          this.m_cellHighlights[slot].SetTintColor(isPicked ? new HDRColor(1.0, 0.68, 0.0, 1.0) : new HDRColor(0.0, 0.85, 0.85, 1.0));
        }
        // Only a skin's own icon is shown. The old fallback drew the weapon's HUD
        // silhouette, which is identical for every skin and told the player nothing.
        if slot < ArraySize(this.m_cellIcons) {
          let variantTDBID = TDBID.Create(this.m_allVariants[variantIndex].id);
          let iconLoaded = this.CanUseGameIcon(variantIndex) && this.ApplyNativeGameIcon(this.m_allVariants[variantIndex].id, this.m_cellIcons[slot]);
          if iconLoaded {
            this.m_cellIcons[slot].SetFitToContent(true);
            this.m_cellIcons[slot].SetScale(Vector2(0.9, 0.9));
          } else {
            iconLoaded = SCPIconResolver.ApplyCustomIcon(variantTDBID, this.m_cellIcons[slot]);
            if iconLoaded {
              this.m_cellIcons[slot].SetFitToContent(false);
              this.m_cellIcons[slot].SetSize(Vector2(this.GetButtonWidth() - 12.0, (this.GetButtonWidth() - 12.0) * this.GetIconAspect()));
              this.m_cellIcons[slot].SetScale(Vector2(1.0, 1.0));
            } else {
              if this.CanUseGameIcon(variantIndex) && this.ApplyGameIcon(this.m_allVariants[variantIndex].id, this.m_cellIcons[slot]) {
                // the game's icons differ in size per gun (280x160 pistols, 320x78..124 rifles): drawn at their own
                // size, a little smaller so the tallest stays clear of the cell's edges - never stretched
                this.m_cellIcons[slot].SetFitToContent(true);
                this.m_cellIcons[slot].SetScale(Vector2(0.9, 0.9));
                iconLoaded = true;
              }
            }
          }
          this.m_cellIcons[slot].SetVisible(iconLoaded);
        }
        if slot < ArraySize(this.m_cellIconicBacks) {
          this.m_cellIconicBacks[slot].SetVisible(!this.m_scopeMode && this.IsIconicLook(this.m_allVariants[variantIndex].id));
        }
      } else {
        this.m_cellButtons[slot].SetText("");
        this.m_cellLabels[slot].SetText("");
        this.m_cellButtons[slot].SetDisabled(true);
        if slot < ArraySize(this.m_cellHighlights) {
          this.m_cellHighlights[slot].SetVisible(false);
        }
        if slot < ArraySize(this.m_cellIcons) {
          this.m_cellIcons[slot].SetVisible(false);
        }
        if slot < ArraySize(this.m_cellIconicBacks) {
          this.m_cellIconicBacks[slot].SetVisible(false);
        }
      }
      if colourCell {
        this.FillColourCell(slot, this.m_allVariants[variantIndex]);
      }

      slot += 1;
    }

    this.RefreshPageIndicator();
    this.RefreshFocus();
  }

  private func RefreshPageIndicator() -> Void {
    if IsDefined(this.m_pagerPanel) {
      this.m_pagerPanel.SetVisible(this.m_pageCount > 1);
    }
    if IsDefined(this.m_uninstallButton) {
      this.m_uninstallButton.GetRootWidget().SetVisible(this.m_pageCount <= 1);   // the page arrows use that end
    }
    if IsDefined(this.m_pageIndicatorText) {
      this.m_pageIndicatorText.SetText(ToString(this.m_currentPage + 1) + " / " + ToString(this.m_pageCount));
    }

    if IsDefined(this.m_prevPageButton) {
      this.m_prevPageButton.SetDisabled(this.m_currentPage <= 0);
    }

    if IsDefined(this.m_nextPageButton) {
      this.m_nextPageButton.SetDisabled(this.m_currentPage >= this.m_pageCount - 1);
    }
  }

  private func BuildFooter(container: wref<inkCompoundWidget>) -> Void {
    let totalWidth: Float = this.GetGridTotalWidth();
    // Fixed widths instead of thirds: the right side holds three buttons (~620px),
    // which never fitted into a third of the popup and spilled over the page arrows.
    // 430, not 300 (29 Sep): the Krausser bonus button + its glyph at PREVIEW's text size need ~410, and
    // Gary wanted the page arrows further from it. The right-hand buttons still fit (about 1,080 of 1,386).
    let sectionHeight: Float = 60.0;

    let footerSeparator: ref<inkRectangle> = new inkRectangle();
    footerSeparator.SetName(n"SCPFooterSeparator");
    footerSeparator.SetFitToContent(false);
    footerSeparator.SetSize(Vector2(totalWidth, 2.0));
    footerSeparator.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    footerSeparator.SetMargin(inkMargin(0.0, 16.0, 0.0, 16.0));
    footerSeparator.Reparent(container);

    // 1.5.0 (Gary, 2 Oct): the look buttons sit CENTRED; the page arrows sit at the left and only show when a
    // gun has more looks than the grid holds (the grid now grows rows first - GetPageSize).
    let footerPanel: ref<inkCanvas> = new inkCanvas();
    footerPanel.SetName(n"SCPFooterPanel");
    footerPanel.SetFitToContent(false);
    footerPanel.SetSize(Vector2(totalWidth, sectionHeight));
    footerPanel.SetMargin(inkMargin(0.0, 0.0, 0.0, 8.0));
    footerPanel.Reparent(container);

    // The Krausser bonus button (29 Sep, Gary): when this gun's look has a twin with the bonus flipped,
    // the footer's left corner offers "ADD / REMOVE KRAUSSER BONUS" instead of the author line. Same look,
    // same tier - it is an ordinary swap to the twin record (core/SkinKrausserTwins.reds).
    // Shown on every gun whose looks can take the bonus - also one never re-skinned, whose look the game
    // picked at random: there the button applies the look you have selected (Gary, 29 Sep: "people
    // might get confused" when it only appeared after a skin change).
    let bonusSelection = SCPSelectionService.Get();
    if !this.m_scopeMode && IsDefined(bonusSelection) && bonusSelection.HasSelection() {
      this.m_krausserTwin = SCPInventoryVariants.KrausserTwinFor(bonusSelection.GetBaseId());
      this.m_hasBonus = StrLen(this.m_krausserTwin) > 0 && !SCPKrausserTwins.TwinAddsBonus(this.m_krausserTwin);
      this.m_bonusAvailable = StrLen(this.m_krausserTwin) > 0 || this.AnyLookTakesBonus();
      // The bonus swaps the gun for a bonus copy - exactly what a quest can trip over: never on a quest gun (7 Oct).
      if SCPExtras.IsQuestWeapon(bonusSelection.GetItemId()) {
        this.m_bonusAvailable = false;
        this.m_krausserTwin = "";
        this.m_hasBonus = false;
      }
      // A gun the game gave a random look is not one of our records, so it has no twin of its own. Ask
      // the game which look it wears and use that look's cell - the button must never change the look.
      if this.m_bonusAvailable && StrLen(this.m_krausserTwin) == 0 {
        this.m_wornLook = bonusSelection.GetWornLook();
        this.m_krausserTwin = this.TwinForWornLook(this.m_wornLook);
        // The game only reports the look of a gun in V's hands. Failing that, a record with a single
        // look can only be wearing that one.
        if StrLen(this.m_krausserTwin) == 0 {
          let only: String = SCPInventoryVariants.OnlyPinnedLookOf(bonusSelection.GetBaseId());
          if StrLen(only) > 0 {
            this.m_wornLook = "(only look) " + SCPInventoryVariants.PinnedAppearance(only);
            this.m_krausserTwin = this.LookWithBonus(only, true);
          }
        }
      }
      this.BonusLog(bonusSelection.GetBaseId());
      // The default status line was set before this was known; put the one with the key hint up.
      if this.m_bonusAvailable && IsDefined(this.m_statusText)
         && StrCmp(this.m_statusText.GetText(), SCPLocalization.Text("status.default")) == 0 {
        this.SetStatusText(this.GetDefaultStatus());
      }
    }
    // The Krausser bonus button itself now sits in the GUN UPGRADES row under this one (1.5.0, Gary 2 Oct: the
    // footer was getting messy) - it changes stats, so it belongs with TIER 5++ and the mod slots.

    let centerInner: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    centerInner.SetName(n"SCPFooterPager");
    centerInner.SetFitToContent(true);
    centerInner.SetAnchor(inkEAnchor.CenterLeft);
    centerInner.SetAnchorPoint(Vector2(0.0, 0.5));
    centerInner.SetMargin(inkMargin(24.0, 0.0, 0.0, 0.0));
    centerInner.SetChildMargin(inkMargin(8.0, 0.0, 8.0, 0.0));
    centerInner.Reparent(footerPanel);
    this.m_pagerPanel = centerInner;


    this.m_prevPageButton = SimpleButton.Create();
    this.m_prevPageButton.SetText("<");
    this.m_prevPageButton.SetWidth(60.0);
    this.m_prevPageButton.GetRootWidget().SetSize(Vector2(60.0, 60.0));
    this.m_prevPageButton.RegisterToCallback(n"OnBtnClick", this, n"OnPrevPageClick");
    this.m_prevPageButton.Reparent(centerInner, this.GetGameController());
    this.m_prevPageButton.SetName(n"SCPPrevPageButton");
    this.TrackHover(this.m_prevPageButton);

    this.m_pageIndicatorText = new inkText();
    this.m_pageIndicatorText.SetName(n"SCPPageIndicatorText");
    this.m_pageIndicatorText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    this.m_pageIndicatorText.SetFontStyle(n"Regular");
    this.m_pageIndicatorText.SetFontSize(32);
    this.m_pageIndicatorText.SetFitToContent(true);
    this.m_pageIndicatorText.SetVAlign(inkEVerticalAlign.Center);
    this.m_pageIndicatorText.SetText("1 / 1");
    this.m_pageIndicatorText.Reparent(centerInner);

    this.m_nextPageButton = SimpleButton.Create();
    this.m_nextPageButton.SetText(">");
    this.m_nextPageButton.SetWidth(60.0);
    this.m_nextPageButton.GetRootWidget().SetSize(Vector2(60.0, 60.0));
    this.m_nextPageButton.RegisterToCallback(n"OnBtnClick", this, n"OnNextPageClick");
    this.m_nextPageButton.Reparent(centerInner, this.GetGameController());
    this.m_nextPageButton.SetName(n"SCPNextPageButton");
    this.TrackHover(this.m_nextPageButton);

    let rightInner: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    rightInner.SetName(n"SCPFooterButtons");
    rightInner.SetFitToContent(true);
    rightInner.SetAnchor(inkEAnchor.Centered);
    rightInner.SetAnchorPoint(Vector2(0.5, 0.5));
    // Wide gaps BETWEEN pairs; each glyph sits in a tight pair with its own button (see SCPGlyphPair).
    // Setting a margin on the glyph itself does nothing - a panel's SetChildMargin overrides whatever
    // its children ask for, which is why two attempts at nudging the glyph changed nothing (18 Sep).
    rightInner.SetChildMargin(inkMargin(34.0, 0.0, 0.0, 0.0));
    rightInner.Reparent(footerPanel);

    // "secondaryAction", not "preview_item": inside a popup that is the action Square actually fires,
    // so the icon shown is the button that really works (Square on a pad, R on a keyboard).
    let previewPair = this.SCPGlyphPair(rightInner, n"secondaryAction");

    this.m_previewButton = SimpleButton.Create();
    this.m_previewButton.SetName(n"SCPPreviewButton");
    this.m_previewButton.SetText(SCPLocalization.Text("button.preview"));
    this.m_previewButton.SetWidth(170.0);
    this.m_previewButton.GetRootWidget().SetSize(Vector2(170.0, 56.0));
    this.m_previewButton.RegisterToCallback(n"OnBtnClick", this, n"OnPreviewButtonClick");
    this.m_previewButton.Reparent(previewPair, this.GetGameController());
    this.TrackHover(this.m_previewButton);
    this.SetButtonFontSize(this.m_previewButton, SCPLocalization.FitSize("button.preview", 26));
    // PREVIEW works in scope mode since build 13: SCPOpenPicker reopens the SCOPE picker after the
    // preview (SCPSelectionService.SetResumeScope). It used to be hidden here because it came back to
    // the gun picker. The game has no vanilla 3D preview of a loose scope; the native previewer takes
    // any ItemID, so ours is handed the scope record - Gary's in-game test decides whether it stays.

    // Triangle. In a popup that action is "call" (call_popup), not "activate_secondary".
    let applyPair = this.SCPGlyphPair(rightInner, n"call");

    this.m_applyButton = SimpleButton.Create();
    this.m_applyButton.SetName(n"SCPApplyButton");
    this.m_applyButton.SetText(SCPLocalization.Text("button.apply"));
    this.m_applyButton.SetWidth(170.0);
    this.m_applyButton.GetRootWidget().SetSize(Vector2(170.0, 56.0));
    this.m_applyButton.RegisterToCallback(n"OnBtnClick", this, n"OnApplyButtonClick");
    this.m_applyButton.Reparent(applyPair, this.GetGameController());
    this.TrackHover(this.m_applyButton);
    this.SetButtonFontSize(this.m_applyButton, SCPLocalization.FitSize("button.apply", 28));

    // Circle. In a popup that action is "cancel" (cancel_popup), which is also Escape / right mouse.
    let closePair = this.SCPGlyphPair(rightInner, n"cancel");

    let closeButton: ref<SimpleButton> = SimpleButton.Create();
    closeButton.SetName(n"SCPCloseButton");
    closeButton.SetText(SCPLocalization.Text("button.close"));
    closeButton.SetWidth(160.0);
    closeButton.GetRootWidget().SetSize(Vector2(160.0, 56.0));

    this.SetButtonFontSize(closeButton, SCPLocalization.FitSize("button.close", 28));
    closeButton.RegisterToCallback(n"OnBtnClick", this, n"OnCloseButtonClick");
    closeButton.Reparent(closePair, this.GetGameController());
    this.TrackHover(closeButton);

    // UNDO LAST goes last, past CLOSE (Gary, 18 Sep). It has no glyph, and sitting between APPLY and
    // CLOSE it broke the run of glyph+button pairs and made the Circle icon look like it belonged to
    // UNDO LAST rather than CLOSE.
    // UNDO LAST has no pad/key of its own: the only spare popup action is the Krausser bonus's L3 /
    // Backspace (test8, 29 Sep: X / R3 never arrived - see BuildFooter's note). The mouse and the stick
    // cursor + Cross still press it. No UNDO LAST in scope mode: it queues a "back" command, which
    // restores the previous GUN, so there it would look like a scope undo and quietly swap the weapon.
    if !this.m_scopeMode {
      let backButton: ref<SimpleButton> = SimpleButton.Create();
      backButton.SetName(n"SCPBackButton");
      backButton.SetText(SCPLocalization.Text("button.undo"));
      backButton.SetWidth(190.0);
      backButton.GetRootWidget().SetSize(Vector2(190.0, 56.0));
      this.SetButtonFontSize(backButton, SCPLocalization.FitSize("button.undo", 28));
      backButton.RegisterToCallback(n"OnBtnClick", this, n"OnBackButtonClick");
      backButton.Reparent(rightInner, this.GetGameController());
      this.TrackHover(backButton);

      // REDO SKIN beside it (Gary, 2 Oct: UNDO LAST remembered one change only - now 6 per gun, both ways)
      let redoButton: ref<SimpleButton> = SimpleButton.Create();
      redoButton.SetName(n"SCPRedoSkinButton");
      redoButton.SetText(SCPLocalization.Text("button.redo_skin"));
      redoButton.SetWidth(190.0);
      redoButton.GetRootWidget().SetSize(Vector2(190.0, 56.0));
      this.SetButtonFontSize(redoButton, SCPLocalization.FitSize("button.redo_skin", 28));
      redoButton.RegisterToCallback(n"OnBtnClick", this, n"OnRedoSkinClick");
      redoButton.Reparent(rightInner, this.GetGameController());
      this.TrackHover(redoButton);
    }

    if !this.m_scopeMode {
      this.BuildUpgradesRow(container, totalWidth);
      this.BuildAttachmentsRow(container, totalWidth);
      this.BuildSkinsOnlyButton(footerPanel);
      this.BuildUninstallButton(footerPanel);
    }

    this.RefreshPageIndicator();
  }

  // 1.7.9-test12 (jriftee, Nexus: the Mod Settings switch did nothing for him; we promised a button in the picker).
  // PREPARE TO UNINSTALL at the LEFT end of the look-button row - the mirror of SKINS ONLY on the right (~420 free on
  // each side in the picture layout). That end holds the page arrows only when a gun has more than one page of looks
  // (past 48): then this button steps aside (RefreshPageIndicator) and the CET console line / Mod Settings remain.
  // It closes the picker and opens the same Confirm popup as Mod Settings (SCPUninstallService.Ask).
  private func BuildUninstallButton(footerPanel: ref<inkCanvas>) -> Void {
    if !this.m_thumbMode {
      return;
    }
    let button: ref<SimpleButton> = SimpleButton.Create();
    this.m_uninstallButton = button;
    button.SetName(n"SCPUninstallButton");
    button.SetText(SCPLocalization.Text("button.prepare_uninstall"));
    button.SetWidth(300.0);
    button.GetRootWidget().SetSize(Vector2(300.0, 56.0));
    button.GetRootWidget().SetAnchor(inkEAnchor.CenterLeft);
    button.GetRootWidget().SetAnchorPoint(Vector2(0.0, 0.5));
    button.GetRootWidget().SetMargin(inkMargin(24.0, 0.0, 0.0, 0.0));
    this.SetButtonFontSize(button, SCPLocalization.FitSize("button.prepare_uninstall", 22));
    button.RegisterToCallback(n"OnBtnClick", this, n"OnUninstallClick");
    button.Reparent(footerPanel, this.GetGameController());
    this.TrackHover(button);
    this.m_uninstallButton.GetRootWidget().SetVisible(this.m_pageCount <= 1);
  }

  protected cb func OnUninstallClick(widget: wref<inkWidget>) {
    this.PrepareUninstall();
  }

  private func PrepareUninstall() -> Void {
    let service = SCPUninstallService.Get();
    let controller: wref<worlduiIGameController> = this.GetGameController();
    // one click arrives twice (the button's own click + the popup's "select"): the second is the same click
    let now: Float = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
    if now - this.m_lastUninstallClick < 0.25 || this.m_scpClosing {
      return;
    }
    this.m_lastUninstallClick = now;
    if !IsDefined(service) {
      return;
    }
    this.CloseBy("PREPARE TO UNINSTALL");
    service.Ask(controller);      // Confirm/Cancel on the inventory menu (or a message saying why it cannot run)
  }

  // SKINS ONLY / SHOW UPGRADES at the right end of the look-button row. Only in the picture layout: the look buttons
  // take ~1,220 of its 2,056 width, centred, which leaves ~420 free on the right for this 250-wide button with a
  // 24 margin (the left end holds the page arrows when a gun has more looks than one page). The 3-column text layout
  // is only 1,348 wide - no room - and the upgrades-only picker IS the upgrade rows: in both the rows always show.
  private func BuildSkinsOnlyButton(footerPanel: ref<inkCanvas>) -> Void {
    let files = SCPStorageService.Get();
    this.m_upgradesHidden = false;
    if !this.m_thumbMode || this.m_upgradesOnly {
      return;
    }
    let button: ref<SimpleButton> = SimpleButton.Create();
    this.m_skinsOnlyButton = button;
    button.SetName(n"SCPSkinsOnlyButton");
    button.SetWidth(250.0);
    button.GetRootWidget().SetSize(Vector2(250.0, 56.0));
    button.GetRootWidget().SetAnchor(inkEAnchor.CenterRight);
    button.GetRootWidget().SetAnchorPoint(Vector2(1.0, 0.5));
    button.GetRootWidget().SetMargin(inkMargin(0.0, 0.0, 24.0, 0.0));
    this.SetButtonFontSize(button, Min(SCPLocalization.FitSize("button.skins_only", 24), SCPLocalization.FitSize("button.show_upgrades", 24)));
    button.RegisterToCallback(n"OnBtnClick", this, n"OnSkinsOnlyClick");
    button.Reparent(footerPanel, this.GetGameController());
    this.TrackHover(button);
    this.m_upgradesHidden = IsDefined(files) && files.SkinsOnly();
    this.ApplyUpgradesVisibility();
  }

  protected cb func OnSkinsOnlyClick(widget: wref<inkWidget>) {
    this.ToggleSkinsOnly();
  }

  private func ToggleSkinsOnly() -> Void {
    let files = SCPStorageService.Get();
    // one click arrives twice (the button's own click + the popup's "select"): the second is the same click
    let now: Float = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
    if !IsDefined(this.m_skinsOnlyButton) || now - this.m_lastToggleTime < 0.25 {
      return;
    }
    this.m_lastToggleTime = now;
    this.m_upgradesHidden = !this.m_upgradesHidden;
    if IsDefined(files) {
      files.SetSkinsOnly(this.m_upgradesHidden);
    }
    this.ApplyUpgradesVisibility();
  }

  // Hidden strips take no room (AffectsLayoutWhenHidden off), so the popup - fitted to its content - closes up.
  private func ApplyUpgradesVisibility() -> Void {
    let defaultText: String;
    if IsDefined(this.m_upgradesBox) {
      this.m_upgradesBox.SetAffectsLayoutWhenHidden(false);
      this.m_upgradesBox.SetVisible(!this.m_upgradesHidden);
    }
    if IsDefined(this.m_attachmentsBox) {
      this.m_attachmentsBox.SetAffectsLayoutWhenHidden(false);
      this.m_attachmentsBox.SetVisible(!this.m_upgradesHidden);
    }
    if IsDefined(this.m_skinsOnlyButton) {
      this.m_skinsOnlyButton.SetText(SCPLocalization.Text(this.m_upgradesHidden ? "button.show_upgrades" : "button.skins_only"));
    }
    if this.m_upgradesHidden && this.IsUpgradeButton(this.m_hoveredButton) {
      this.m_hoveredButton = n"None";     // its strip is gone: Cross must not press it
    }
    // the default line names the Krausser key while that button is on screen; follow the strip
    if IsDefined(this.m_statusText) {
      defaultText = this.m_statusText.GetText();
      if StrCmp(defaultText, SCPLocalization.Text("status.default_bonus")) == 0
          || StrCmp(defaultText, SCPLocalization.Text("status.default")) == 0 {
        this.SetStatusText(this.GetDefaultStatus());
      }
    }
  }

  // Every button that lives in the GUN UPGRADES or ATTACHMENTS strip.
  private func IsUpgradeButton(name: CName) -> Bool {
    return Equals(name, n"SCPKrausserBonusButton") || Equals(name, n"SCPExtrasTierButton")
      || Equals(name, n"SCPExtrasMinusButton") || Equals(name, n"SCPExtrasPlusButton")
      || Equals(name, n"SCPExtrasRestoreButton") || Equals(name, n"SCPExtrasUndoButton")
      || Equals(name, n"SCPExtrasRedoButton") || Equals(name, n"SCPScopeTierButton")
      || Equals(name, n"SCPScopeRestoreButton") || Equals(name, n"SCPMuzzleTierButton")
      || Equals(name, n"SCPMuzzleRestoreButton") || Equals(name, n"SCPModsMaxButton")
      || Equals(name, n"SCPModsRestoreButton") || Equals(name, n"SCPMaxAllButton")
      || Equals(name, n"SCPRestoreAllButton");
  }

  // GUN UPGRADES (1.5.0, Gary 2 Oct: "the layout is getting really messy"). Everything that changes a gun's STATS
  // sits together in one framed strip under the look buttons:
  //   GUN UPGRADES   [L3] ADD KRAUSSER BONUS   TIER 5++   MOD SLOTS [-] 3 / 6 [+]            RESTORE DEFAULT
  // Look buttons stay on the row above (PREVIEW / APPLY / CLOSE / UNDO LAST). Nothing here acts unless pressed;
  // the work is in core/GameplayExtras.reds (SCPExtrasSystem) and the Krausser swap as before.
  private func BuildUpgradesRow(container: wref<inkCompoundWidget>, totalWidth: Float) -> Void {
    let selection = SCPSelectionService.Get();
    let box: ref<inkCanvas> = new inkCanvas();
    this.m_upgradesBox = box;
    box.SetName(n"SCPUpgradesBox");
    box.SetFitToContent(false);
    box.SetSize(Vector2(totalWidth, 80.0));
    box.SetMargin(inkMargin(0.0, 6.0, 0.0, 8.0));
    box.Reparent(container);

    // a faint red panel with the separator colour, so the strip reads as one group
    let back: ref<inkRectangle> = new inkRectangle();
    back.SetName(n"SCPUpgradesBack");
    back.SetAnchor(inkEAnchor.Fill);
    back.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    back.SetOpacity(0.18);
    back.Reparent(box);

    // One full-width row: [label + Krausser] <gap> [TIER 5++ .. REDO MOD] <gap> [RESTORE DEFAULT]. The two gaps are
    // stretch spacers, so they are always equal (Gary, 2 Oct: more space before RESTORE than after the Krausser
    // button). Without the Krausser button the middle group simply sits centred between label and RESTORE.
    let row: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    row.SetName(n"SCPUpgradesRow");
    row.SetFitToContent(false);
    row.SetSize(Vector2(totalWidth - 48.0, 80.0));
    row.SetAnchor(inkEAnchor.CenterLeft);
    row.SetAnchorPoint(Vector2(0.0, 0.5));
    row.SetMargin(inkMargin(24.0, 0.0, 0.0, 0.0));
    row.Reparent(box);

    let left: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    left.SetName(n"SCPUpgradesLeft");
    left.SetFitToContent(true);
    left.SetVAlign(inkEVerticalAlign.Center);
    left.SetChildMargin(inkMargin(0.0, 0.0, 22.0, 0.0));
    left.Reparent(row);

    let label: ref<inkText> = this.CreateInfoText(SCPLocalization.Text("popup.extras_label"));
    label.SetFontStyle(n"Medium");
    label.SetFontSize(SCPLocalization.FitSize("popup.extras_label", 28));
    label.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
    label.SetVAlign(inkEVerticalAlign.Center);
    label.Reparent(left);

    if this.m_bonusAvailable {
      // L3 / Backspace: "popup_goto_messenger" (UINotifications). Footer buttons cannot take pad focus,
      // so without a shortcut Cross just picked the focused look (Gary, 29 Sep).
      // It is the ONLY spare popup action: test8 tried brightness_settings (Z / L3) and
      // controller_settings (X / R3) and neither arrived - both, like run_benchmark (B) and every other
      // thumbstick/letter candidate, are SIEJADependent="true" in inputUserMappings.xml, which the working
      // one is not. popup_goto (Tab) is also Square = PREVIEW. Other keys need Input Loader (not a
      // requirement of this mod, and Gary does not want one added).
      let bonusPair = this.SCPGlyphPair(left, n"popup_goto_messenger");
      bonusPair.SetVAlign(inkEVerticalAlign.Center);
      let bonusButton: ref<SimpleButton> = SimpleButton.Create();
      this.m_bonusButton = bonusButton;
      bonusButton.SetName(n"SCPKrausserBonusButton");
      bonusButton.SetText(SCPLocalization.Text(this.m_hasBonus ? "button.bonus_remove" : "button.bonus_add"));
      bonusButton.SetWidth(320.0);
      bonusButton.GetRootWidget().SetSize(Vector2(320.0, 52.0));
      this.SetButtonFontSize(bonusButton, Min(SCPLocalization.FitSize("button.bonus_add", 24), SCPLocalization.FitSize("button.bonus_remove", 24)));
      bonusButton.RegisterToCallback(n"OnBtnClick", this, n"OnKrausserBonusClick");
      bonusButton.Reparent(bonusPair, this.GetGameController());
      this.TrackHover(bonusButton);
    }

    this.AddUpgradesSpacer(row);

    let mid: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    mid.SetName(n"SCPUpgradesMiddle");
    mid.SetFitToContent(true);
    mid.SetVAlign(inkEVerticalAlign.Center);
    mid.SetChildMargin(inkMargin(0.0, 0.0, 22.0, 0.0));
    mid.Reparent(row);

    this.AddExtrasButton(mid, n"SCPExtrasTierButton", "button.extras_tier", 200.0, n"OnExtrasTierClick");

    // MOD SLOTS [-] 3 / 6 [+] - one tight unit, its own smaller gaps
    let stepper: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    stepper.SetName(n"SCPExtrasStepper");
    stepper.SetFitToContent(true);
    stepper.SetVAlign(inkEVerticalAlign.Center);
    stepper.SetChildMargin(inkMargin(0.0, 0.0, 12.0, 0.0));
    stepper.Reparent(mid);

    let slotsLabel: ref<inkText> = this.CreateInfoText(SCPLocalization.Text("popup.extras_slots_label"));
    slotsLabel.SetFontSize(SCPLocalization.FitSize("popup.extras_slots_label", 26));
    slotsLabel.SetVAlign(inkEVerticalAlign.Center);
    slotsLabel.Reparent(stepper);

    this.AddExtrasButton(stepper, n"SCPExtrasMinusButton", "button.extras_slot_minus", 64.0, n"OnExtrasMinusClick");

    this.m_extrasCountText = this.CreateInfoText("");
    this.m_extrasCountText.SetFontStyle(n"Medium");
    this.m_extrasCountText.SetFontSize(SCPLocalization.FitSize("popup.extras_count_melee", 28));
    this.m_extrasCountText.SetVAlign(inkEVerticalAlign.Center);
    this.m_extrasCountText.Reparent(stepper);

    this.AddExtrasButton(stepper, n"SCPExtrasPlusButton", "button.extras_slot_plus", 64.0, n"OnExtrasPlusClick");

    // UNDO / REDO for the buttons in this row (Gary, 2 Oct) - separate from the look row's UNDO LAST, which swaps
    // the whole gun back.
    this.AddExtrasButton(mid, n"SCPExtrasUndoButton", "button.extras_undo", 190.0, n"OnExtrasUndoClick");
    this.AddExtrasButton(mid, n"SCPExtrasRedoButton", "button.extras_redo", 190.0, n"OnExtrasRedoClick");

    this.AddUpgradesSpacer(row);

    // RESTORE DEFAULT on its own at the far right, away from the buttons that add things
    let right: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    right.SetName(n"SCPUpgradesRight");
    right.SetFitToContent(true);
    right.SetVAlign(inkEVerticalAlign.Center);
    if this.m_bonusAvailable {
      // the glyph pair keeps its 24 after the Krausser button (SCPGlyphPair child margin), so the left gap was 24
      // wider (Gary, test14) - the same 24 in front of RESTORE evens it out
      right.SetMargin(inkMargin(24.0, 0.0, 0.0, 0.0));
    }
    right.Reparent(row);
    this.AddExtrasButton(right, n"SCPExtrasRestoreButton", "button.extras_restore", 300.0, n"OnExtrasRestoreClick");

    // the 6 cap is checked when the picker opens too (a workbench upgrade outside the picker), and the log
    // records what the gun has before anything is pressed
    let system = SCPExtrasSystem.Get(GetGameInstance());
    let player = GetPlayer(GetGameInstance());
    if IsDefined(system) && IsDefined(player) && IsDefined(selection) && selection.HasSelection() {
      system.Trim(player, selection.GetItemId());
      system.Heal(player, selection.GetItemId());
      system.LogGun(player, selection.GetItemId());
    }
    this.RefreshExtrasCount();
  }

  // ATTACHMENTS (1.6.0, Gary 3 Oct): a second strip under GUN UPGRADES, same look, for the gun's attachments. It
  // starts with one button and has room for what Gary plans next (mods to max, a "maximize all").
  //   ATTACHMENTS   SCOPE + MUZZLE TIER 5
  private func BuildAttachmentsRow(container: wref<inkCompoundWidget>, totalWidth: Float) -> Void {
    let box: ref<inkCanvas> = new inkCanvas();
    this.m_attachmentsBox = box;
    box.SetName(n"SCPAttachmentsBox");
    box.SetFitToContent(false);
    box.SetSize(Vector2(totalWidth, 80.0));
    box.SetMargin(inkMargin(0.0, 0.0, 0.0, 8.0));
    box.Reparent(container);

    let back: ref<inkRectangle> = new inkRectangle();
    back.SetName(n"SCPAttachmentsBack");
    back.SetAnchor(inkEAnchor.Fill);
    back.SetTintColor(new HDRColor(0.55, 0.04, 0.04, 1.0));
    back.SetOpacity(0.18);
    back.Reparent(box);

    let row: ref<inkHorizontalPanel> = new inkHorizontalPanel();
    row.SetName(n"SCPAttachmentsRow");
    row.SetFitToContent(true);
    row.SetAnchor(inkEAnchor.CenterLeft);
    row.SetAnchorPoint(Vector2(0.0, 0.5));
    row.SetMargin(inkMargin(24.0, 0.0, 0.0, 0.0));
    row.SetChildMargin(inkMargin(0.0, 0.0, 16.0, 0.0));
    row.Reparent(box);

    let label: ref<inkText> = this.CreateInfoText(SCPLocalization.Text("popup.parts_label"));
    label.SetFontStyle(n"Medium");
    label.SetFontSize(SCPLocalization.FitSize("popup.parts_label", 28));
    label.SetTintColor(new HDRColor(0.0, 0.85, 0.85, 1.0));
    label.SetVAlign(inkEVerticalAlign.Center);
    label.Reparent(row);

    // one pair per part, each with its own restore (Gary, 3 Oct: clearer which part has no Tier 5); the wider gap
    // between the pairs keeps them reading as two groups
    // pairs (upgrade + its restore) with a wider gap between them; MAXIMIZE ALL last (Gary, 4 Oct: no slots in it)
    this.AddExtrasButton(row, n"SCPScopeTierButton", "button.scope_tier", 200.0, n"OnScopeTierClick");
    this.AddExtrasButton(row, n"SCPScopeRestoreButton", "button.scope_restore", 228.0, n"OnScopeRestoreClick");
    this.AddPairGap(row);
    this.AddExtrasButton(row, n"SCPMuzzleTierButton", "button.muzzle_tier", 200.0, n"OnMuzzleTierClick");
    this.AddExtrasButton(row, n"SCPMuzzleRestoreButton", "button.muzzle_restore", 228.0, n"OnMuzzleRestoreClick");
    this.AddPairGap(row);
    this.AddExtrasButton(row, n"SCPModsMaxButton", "button.mods_max", 200.0, n"OnModsMaxClick");
    this.AddExtrasButton(row, n"SCPModsRestoreButton", "button.mods_restore", 200.0, n"OnModsRestoreClick");
    this.AddPairGap(row);
    this.AddExtrasButton(row, n"SCPMaxAllButton", "button.max_all", 200.0, n"OnMaxAllClick");
    this.AddExtrasButton(row, n"SCPRestoreAllButton", "button.restore_all", 200.0, n"OnRestoreAllClick");
  }

  private func AddPairGap(row: ref<inkHorizontalPanel>) -> Void {
    let gap: ref<inkCanvas> = new inkCanvas();
    gap.SetSize(Vector2(6.0, 20.0));
    gap.Reparent(row);
  }

  // SCOPE / MUZZLE TIER 5 and their RESTOREs: Lua swaps that one part; the picker stays open (like the Krausser
  // button) and says what happened when the swap-finished signal arrives (SCPBonusSwapDone -> PartsStatus).
  protected cb func OnScopeTierClick(widget: wref<inkWidget>) { this.QueueParts("up", "scope", "status.scope_working"); }
  protected cb func OnScopeRestoreClick(widget: wref<inkWidget>) { this.QueueParts("down", "scope", "status.scope_restoring"); }
  protected cb func OnMuzzleTierClick(widget: wref<inkWidget>) { this.QueueParts("up", "muzzle", "status.muzzle_working"); }
  protected cb func OnMuzzleRestoreClick(widget: wref<inkWidget>) { this.QueueParts("down", "muzzle", "status.muzzle_restoring"); }
  protected cb func OnModsMaxClick(widget: wref<inkWidget>) { this.QueueParts("up", "mods", "status.mods_working"); }
  protected cb func OnModsRestoreClick(widget: wref<inkWidget>) { this.QueueParts("down", "mods", "status.mods_restoring"); }
  protected cb func OnMaxAllClick(widget: wref<inkWidget>) { this.MaximizeAll(); }
  protected cb func OnRestoreAllClick(widget: wref<inkWidget>) { this.RestoreAll(); }

  // RESTORE ALL = RESTORE SCOPE + MUZZLE + MODS (Lua) - NOT the gun's tier or slots any more: RESTORE DEFAULT does
  // those (Gary, 4 Oct test8; test6-8 ran RESTORE DEFAULT after it).
  private func RestoreAll() -> Void {
    if this.m_bonusPending {
      return;
    }
    this.TierLogStart("RESTORE ALL", true);
    this.QueueParts("down", "all", "status.restore_all_working");
  }

  // MAXIMIZE ALL = TIER 5++ (here, like the GUN UPGRADES button) + scope, muzzle and mods to their strongest records (Lua).
  private func MaximizeAll() -> Void {
    if this.m_bonusPending {
      return;
    }
    this.TierLogStart("MAXIMIZE ALL", true);
    let selection = SCPSelectionService.Get();
    let system = SCPExtrasSystem.Get(GetGameInstance());
    let player = GetPlayer(GetGameInstance());
    if IsDefined(selection) && selection.HasSelection() && IsDefined(system) && IsDefined(player) {
      system.SetGunWasMax(system.IsMaxTier(player, selection.GetItemId()));
    }
    this.RunExtras(0);
    this.m_lastExtrasAction = -1;      // QueueParts' double-click guard is a different button
    this.QueueParts("up", "all", "status.max_all_working");
  }

  private func QueueParts(direction: String, kind: String, workingKey: String) -> Void {
    let selection = SCPSelectionService.Get();
    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("status.select_weapon_first"));
      return;
    }
    if this.m_bonusPending {
      return;      // one swap at a time
    }
    // one click arrives twice (button + popup "select"); the second within a quarter second is the same click
    let now: Float = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
    if this.m_lastExtrasAction == 7 && now - this.m_lastExtrasTime < 0.25 {
      return;
    }
    this.m_lastExtrasAction = 7;
    this.m_lastExtrasTime = now;
    if !Equals(kind, "all") {
      this.TierLogStart(kind + " " + direction, false);
    }
    let itemMode: wref<InventoryItemModeLogicController> = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPRememberFilter(false);   // a part swap: one swap-finished signal, the gun stays the same item
    }
    selection.SetReopenAfterSwap("status.parts_result");
    let bridgeState = SCPBridgeStateService.Get();
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);   // Lua turns it off after each command it takes
    }
    if SCPCommandBridge.QueuePartsTier(selection.GetItemKey(), selection.GetBaseId(), direction, kind) {
      this.m_bonusPending = true;
      this.m_commandQueued = true;    // closing the picker mid-swap must not switch the bridge off before Lua reads it
      this.SetStatusText(SCPLocalization.Text(SCPExtras.WeaponKey(workingKey, selection.GetItemId())));
    } else {
      selection.TakeReopenStatus();   // nothing was sent - no reopen later
      this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
    }
  }

  // An invisible widget that takes whatever width is left in the row (two of them = two equal gaps).
  private func AddUpgradesSpacer(row: ref<inkHorizontalPanel>) -> Void {
    let gap: ref<inkCanvas> = new inkCanvas();
    gap.SetName(n"SCPUpgradesGap");
    gap.SetSizeRule(inkESizeRule.Stretch);
    gap.SetSize(Vector2(20.0, 20.0));
    gap.Reparent(row);
  }

  private func AddExtrasButton(row: ref<inkHorizontalPanel>, name: CName, textKey: String, width: Float, callback: CName) -> Void {
    let button: ref<SimpleButton> = SimpleButton.Create();
    button.SetName(name);
    button.SetText(SCPLocalization.Text(textKey));
    button.SetWidth(width);
    button.GetRootWidget().SetSize(Vector2(width, 52.0));
    this.SetButtonFontSize(button, SCPLocalization.FitSize(textKey, 24));
    button.RegisterToCallback(n"OnBtnClick", this, callback);
    button.Reparent(row, this.GetGameController());
    this.TrackHover(button);
    // 1.6.6: on a melee weapon the gun-only buttons are greyed out (Codeware's disabled state: no click), and
    // PressHoveredButton skips them too, so Cross on one does nothing.
    // 1.7.4: melee weapons have MOD SLOTS, MODS TO MAX and MAXIMIZE ALL too; only SCOPE / MUZZLE stay greyed on them.
    // A weapon with no mod slots of any kind (knuckles...) keeps the slot and mod buttons greyed as well.
    if (SCPInventoryPopup.IsAttachmentOnlyButton(name) && this.SelectedIsMelee())
        || (SCPInventoryPopup.IsSlotModButton(name) && !this.SelectedHasExtras()) {
      button.SetDisabled(true);
      ArrayPush(this.m_greyedButtons, name);
    }
  }

  // SCOPE / MUZZLE: guns only (a melee weapon has neither).
  private static func IsAttachmentOnlyButton(name: CName) -> Bool {
    return Equals(name, n"SCPScopeTierButton") || Equals(name, n"SCPScopeRestoreButton")
      || Equals(name, n"SCPMuzzleTierButton") || Equals(name, n"SCPMuzzleRestoreButton");
  }

  // MOD SLOTS - / +, MODS TO MAX / RESTORE MODS, MAXIMIZE ALL / RESTORE ALL: guns and melee weapons (1.7.4, melee mod
  // slots are Blade / Blunt / Throwable_WeaponMod1-2 in the 2.5 tweak sources; SCPExtras.IsMeleeType).
  private static func IsSlotModButton(name: CName) -> Bool {
    return Equals(name, n"SCPExtrasMinusButton") || Equals(name, n"SCPExtrasPlusButton")
      || Equals(name, n"SCPModsMaxButton") || Equals(name, n"SCPModsRestoreButton")
      || Equals(name, n"SCPMaxAllButton") || Equals(name, n"SCPRestoreAllButton");
  }

  // 1.6.6: "This gun keeps its own look..." read wrong on a melee weapon. The existing line that says what works
  // on melee instead ("Extra mod slots are for guns only. TIER 5++ works on any weapon.") - no new text to translate.
  private func UpgradesOnlyStatusKey() -> String {
    return this.SelectedIsMelee() ? "status.default_upgrades_only_melee" : "status.default_upgrades_only";
  }

  private func SelectedHasExtras() -> Bool {
    let selection = SCPSelectionService.Get();
    return IsDefined(selection) && selection.HasSelection() && SCPExtras.IsExtrasItem(selection.GetItemId());
  }

  private func SelectedIsMelee() -> Bool {
    let selection = SCPSelectionService.Get();
    return IsDefined(selection) && selection.HasSelection() && !SCPExtras.IsRangedItem(selection.GetItemId());
  }

  private func RefreshExtrasCount() -> Void {
    let selection = SCPSelectionService.Get();
    let system = SCPExtrasSystem.Get(GetGameInstance());
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(this.m_extrasCountText) {
      return;
    }
    if !IsDefined(system) || !IsDefined(player) || !IsDefined(selection) || !selection.HasSelection() {
      this.m_extrasCountText.SetText("");
      return;
    }
    if !SCPExtras.IsExtrasItem(selection.GetItemId()) {
      this.m_extrasCountText.SetText("-");     // knuckles and the like: no mod slots at all (the button is greyed)
      return;
    }
    this.m_extrasCountText.SetText(SCPLocalization.Text1("popup.extras_count", "n",
      IntToString(system.SlotCount(player, selection.GetItemId()))));
  }

  // One handler for all four: run the action on the selected gun, show its message, redraw the inventory behind.
  private func RunExtras(action: Int32) -> Void {
    let selection = SCPSelectionService.Get();
    let system = SCPExtrasSystem.Get(GetGameInstance());
    let player = GetPlayer(GetGameInstance());
    let key: String;
    let itemMode: wref<InventoryItemModeLogicController>;
    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("status.select_weapon_first"));
      return;
    }
    if !IsDefined(system) || !IsDefined(player) {
      this.SetStatusWarning(SCPLocalization.Text("status.extras_failed"));
      return;
    }
    // One click arrives twice - the button's own click AND the popup's "select" (PressHoveredButton) - so MOD
    // SLOT + went up in 2s (Gary, test2). The second one within a quarter second is the same click.
    let now: Float = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
    if this.m_lastExtrasAction == action && now - this.m_lastExtrasTime < 0.25 {
      return;
    }
    this.m_lastExtrasAction = action;
    this.m_lastExtrasTime = now;
    // UNDO (4) / REDO (5) move along the history; every other button is recorded in it when it changed the gun
    if action == 4 {
      key = system.Undo(player, selection.GetItemId());
    } else {
      if action == 5 {
        key = system.Redo(player, selection.GetItemId());
      } else {
        let before: ref<SCPGunState> = system.Capture(player, selection.GetItemId());
        let label: String;
        switch action {
          case 0: key = system.TierUp(player, selection.GetItemId()); label = "TIER 5++"; this.TierLogStart(label, false); break;
          case 1: key = system.SlotMinus(player, selection.GetItemId()); label = "MOD SLOT -"; break;
          case 2: key = system.SlotPlus(player, selection.GetItemId()); label = "MOD SLOT +"; break;
          default: key = system.Restore(player, selection.GetItemId()); label = "RESTORE DEFAULT"; this.TierLogStart(label, false);
        }
        if StrBeginsWith(key, "status.extras_tier_done") || Equals(key, "status.extras_slot_added")
           || Equals(key, "status.extras_slot_removed") || Equals(key, "status.extras_slot_removed_moved")
           || Equals(key, "status.extras_restored") {
          system.Record(selection.GetItemId(), label, before, system.Capture(player, selection.GetItemId()));
        }
      }
    }
    this.SetStatusText(SCPLocalization.Text1(SCPExtras.WeaponKey(key, selection.GetItemId()), "n", IntToString(system.SlotCount(player, selection.GetItemId()))));
    this.RefreshExtrasCount();
    itemMode = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPAfterExtras();
    }
    // RESTORE DEFAULT = the gun's tier + its original look; the attachments have their own RESTORE buttons
    if action == 3 {
      this.RestoreOriginalLook(Equals(key, "status.extras_restored"));
    }
  }

  // RESTORE DEFAULT's second half (Gary, 4 Oct test8/test9): the gun goes back to its ORIGINAL LOOK - the look it wore
  // before the mod first changed it (SCPExtrasSystem keeps record + seed from the first skin change on). A gun changed
  // before 1.6.0 has no saved look: an iconic (or a copy of one) then goes back to its own record, exactly like the
  // picker's "Original" cell; since 1.7.5 a plain gun goes back to its game record too, in a look the game picks. A
  // Krausser bonus stays, as APPLY keeps it. The swap runs behind the open picker like the Krausser button;
  // SCPBonusSwapDone shows the line. True when a swap was sent.
  private func RestoreOriginalLook(tierChanged: Bool) -> Bool {
    let selection = SCPSelectionService.Get();
    let extras = SCPExtrasSystem.Get(GetGameInstance());
    let baseId: String;
    let original: String = "";
    let target: String;
    let seed: Uint32 = 0u;
    if this.m_scopeMode || this.m_bonusPending || !IsDefined(selection) || !selection.HasSelection() {
      return false;
    }
    baseId = selection.GetBaseId();
    if IsDefined(extras) {
      original = extras.OriginalLook(selection.GetItemId());
      seed = extras.OriginalSeed(selection.GetItemId());
      // 1.7.6-test3 (Gary, 8 Nov: Death and Taxes / Prejudice stayed in the Tamayura / Nowaki look): an iconic never
      // drops as one of OUR look copies, so a saved original that is one (Items.SCPI_X__look, Items.SCPJ_X__look) was
      // only the look the gun wore when the mod first swapped it - a console-spawned copy, or a gun first changed
      // before 1.6.0 kept looks. Its real original is the iconic itself: Items.X (Items.SCPJ_X__original when the
      // saved copy had the bonus). Give 'Em Guns originals ("GiveEmGuns.Items.X") are not touched.
      let iconicOwn: String = SCPInventoryVariants.IconicOwnFor(original);
      if StrLen(iconicOwn) > 0 {
        SCPExtras.Log("RESTORE DEFAULT: saved original " + original + " is a look copy - using " + iconicOwn);
        original = iconicOwn;
        seed = 0u;
      } else {
        if extras.WearsOriginalLook(selection.GetItemId()) {
          return false;          // it wears its original look already
        }
      }
    }
    // 1.7.5 (DarkNbMv): with no saved look, a PLAIN gun goes back to its game record too (it used to keep our look
    // record, which vanishes when the mod is removed). The game then picks that record's look, as it did when the gun
    // first dropped. A gun already on its game record has nothing to go back to (caught below: same record, no seed).
    if StrLen(original) == 0 || !IsDefined(TweakDBInterface.GetRecord(TDBID.Create(original))) {
      original = SCPInventoryVariants.VanillaIdFor(baseId);
      seed = 0u;
    }
    target = SCPInventoryVariants.KeepBonusLook(baseId, original);
    // 1.7.7 (Gary: every gun keeps the Krausser bonus on RESTORE DEFAULT; only REMOVE KRAUSSER BONUS takes it away).
    // KeepBonusLook finds the bonus twin of a look RECORD. An original look that is a game record + seed has no twin:
    // the bonus record of the look it wore (its appearance, noted at the first skin change - NoteWornLook) is used
    // instead, the way the bonus button finds the twin of a gun the game gave a random look.
    if SCPInventoryVariants.HasKrausserBonus(baseId) && !SCPInventoryVariants.HasKrausserBonus(target) {
      let look: String = IsDefined(extras) ? extras.OriginalLookName(selection.GetItemId()) : "";
      if StrLen(look) == 0 && SCPInventoryVariants.BeginsWith(target, "Items.SCP") {
        look = SCPInventoryVariants.PinnedAppearance(target);
      }
      let kept: String = this.TwinForWornLook(look);
      if StrLen(kept) > 0 && SCPInventoryVariants.HasKrausserBonus(kept) && SCPInventoryVariants.RecordExists(kept) {
        SCPExtras.Log("RESTORE DEFAULT: " + target + " (look " + look + ") with the Krausser bonus kept: " + kept);
        target = kept;
        seed = 0u;
      } else {
        // the original look is not known (first changed in the picker while the game could not say which look the gun
        // wore): the bonus stays and so does the look - only the tier was restored
        SCPExtras.Log("RESTORE DEFAULT: original look of " + target + " not known - look and Krausser bonus kept");
        return false;
      }
    }
    if StrLen(target) == 0 || !IsDefined(TweakDBInterface.GetRecord(TDBID.Create(target))) {
      return false;
    }
    if StrCmp(target, baseId) == 0 && seed == 0u {
      return false;              // same record and no seed to pin: nothing would change (a new seed would re-roll it)
    }
    let itemMode: wref<InventoryItemModeLogicController> = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPRememberFilter(true);
    }
    selection.SetReopenAfterSwap(tierChanged ? "status.extras_restored_look" : "status.extras_look_restored");
    let bridgeState = SCPBridgeStateService.Get();
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);
    }
    SCPSwapSignal.NoteNextReason(n"restore");    // 1.7.8-cwc-test1 public signal
    if SCPCommandBridge.QueueSwapSeed(selection.GetItemKey(), baseId, target, seed) {
      this.m_bonusPending = true;
      this.m_commandQueued = true;
      this.SetStatusText(SCPLocalization.Text("status.extras_restoring_look"));
      return true;
    }
    selection.TakeReopenStatus();
    return false;
  }

  // bug A logging (core/WeaponSkinChanger.reds SCPTierLog): what each copy of the gun's data says after a button
  private func TierLogStart(button: String, fresh: Bool) -> Void {
    let selection = SCPSelectionService.Get();
    let itemMode: wref<InventoryItemModeLogicController> = IsDefined(selection) ? selection.GetItemModeController() : null;
    if IsDefined(itemMode) {
      itemMode.SCPTierLogStart(button, fresh);
    }
  }

  protected cb func OnExtrasTierClick(widget: wref<inkWidget>) { this.RunExtras(0); }
  protected cb func OnExtrasMinusClick(widget: wref<inkWidget>) { this.RunExtras(1); }
  protected cb func OnExtrasPlusClick(widget: wref<inkWidget>) { this.RunExtras(2); }
  protected cb func OnExtrasRestoreClick(widget: wref<inkWidget>) { this.RunExtras(3); }
  protected cb func OnExtrasUndoClick(widget: wref<inkWidget>) { this.RunExtras(4); }
  protected cb func OnExtrasRedoClick(widget: wref<inkWidget>) { this.RunExtras(5); }

  // One glyph + its button in a tight little row, so the icon reads as belonging to the button after
  // it. The footer row spaces these pairs widely apart; inside a pair the gap is small.
  private final func SCPGlyphPair(parent: ref<inkCompoundWidget>, action: CName) -> ref<inkHorizontalPanel> {
    let pair = new inkHorizontalPanel();
    pair.SetName(n"SCPGlyphPair");
    pair.SetFitToContent(true);
    pair.SetVAlign(inkEVerticalAlign.Center);
    // 24, not 10: at 10 the glyph read as stuck to the button's edge (Gary, 20 Sep). The gap BETWEEN
    // pairs is 34 (rightInner), so keep this comfortably under that or the pairs stop reading as pairs.
    pair.SetChildMargin(inkMargin(0.0, 0.0, 24.0, 0.0));
    pair.Reparent(parent);
    this.SCPAddInputGlyph(pair, action);
    return pair;
  }

  // Puts a pad shortcut's icon in front of a footer button. The icon must not be hard-coded - the same
  // action is Square on a PlayStation pad, X on an Xbox pad and a key on a keyboard - so the game's own
  // inkInputDisplayController is spawned and told the action; it picks the icon from whatever is
  // plugged in and follows the player if they switch. (Its atlases icons_prospero / icons_durango /
  // icons_keyboard all name the face buttons a/b/x/y, and nothing in redscript reports the current
  // device, which is why we do not draw it ourselves.)
  //
  // The action names are the POPUP ones, not the inventory ones: PREVIEW = "secondaryAction" (Square),
  // APPLY = "call" (Triangle), CLOSE = "cancel" (Circle). See HANDOFF's gotchas.
  //
  // Clicking a glyph does what its button does - they look clickable, so they are. A failed spawn is
  // ignored, so this can never cost us the footer.
  private final func SCPAddInputGlyph(parent: ref<inkCompoundWidget>, action: CName) -> Void {
    let controller = this.GetGameController();
    if !IsDefined(controller) || !IsDefined(parent) {
      return;
    }
    let widget = controller.SpawnFromExternal(parent,
      r"base\\gameplay\\gui\\common\\buttons\\base_buttons.inkwidget", n"inputDisplayController");
    if !IsDefined(widget) {
      return;
    }
    // Named after its action so the click handler knows which button it belongs to.
    widget.SetName(action);
    widget.SetVAlign(inkEVerticalAlign.Center);
    // Spacing is the pair row's job (SCPGlyphPair) - a margin set here is overridden by the parent.
    widget.SetInteractive(true);
    widget.RegisterToCallback(n"OnRelease", this, n"OnInputGlyphRelease");
    let display = widget.GetController() as inkInputDisplayController;
    if IsDefined(display) {
      display.SetInputAction(action);
    }
  }

  protected cb func OnInputGlyphRelease(evt: ref<inkPointerEvent>) -> Bool {
    if !evt.IsAction(n"click") {
      return true;
    }

    let target = evt.GetTarget();
    if !IsDefined(target) {
      return true;
    }

    let name: CName = target.GetName();
    if Equals(name, n"call") {
      this.OnApplyButtonClick(null);
    } else {
      if Equals(name, n"cancel") {
        this.OnCloseButtonClick(null);
      } else {
        if Equals(name, n"popup_goto_messenger") {
          if !this.m_upgradesHidden {
            this.OnKrausserBonusClick(null);
          }
        } else {
          this.PreviewChosen();            // a mouse click on the PREVIEW glyph = the button
        }
      }
    }
    return true;
  }

  // Which footer button the cursor is on. With the pad's stick cursor, Cross sends "proceed"/"select",
  // which OnGlobalReleaseInput used to turn into "pick the focused look" even with the cursor on a button
  // (Gary, 29 Sep: cursor on ADD KRAUSSER BONUS + Cross selected Pimp 2). Now Cross presses that button.
  private let m_hoveredButton: CName;

  private func TrackHover(button: ref<SimpleButton>) -> Void {
    let root = button.GetRootWidget();
    if IsDefined(root) {
      root.RegisterToCallback(n"OnHoverOver", this, n"OnFooterHoverOver");
      root.RegisterToCallback(n"OnHoverOut", this, n"OnFooterHoverOut");
    }
  }

  protected cb func OnFooterHoverOver(evt: ref<inkPointerEvent>) -> Bool {
    let w = evt.GetCurrentTarget();
    if IsDefined(w) {
      this.m_hoveredButton = w.GetName();
    }
    return false;
  }

  protected cb func OnFooterHoverOut(evt: ref<inkPointerEvent>) -> Bool {
    let w = evt.GetCurrentTarget();
    if IsDefined(w) && Equals(w.GetName(), this.m_hoveredButton) {
      this.m_hoveredButton = n"None";
    }
    return false;
  }

  // Cross/X with the cursor on a footer button: press it. false = not on one.
  private func PressHoveredButton() -> Bool {
    let name: CName = this.m_hoveredButton;
    if ArrayContains(this.m_greyedButtons, name) { return true; }
    if this.m_upgradesHidden && this.IsUpgradeButton(name) { return true; }   // SKINS ONLY: that strip is hidden
    if Equals(name, n"SCPSkinsOnlyButton") { this.ToggleSkinsOnly(); return true; }
    if Equals(name, n"SCPUninstallButton") { this.PrepareUninstall(); return true; }
    if this.HoveredTab(name) >= 0 { this.SwitchTab(this.HoveredTab(name)); return true; }   // 1.7.8-cwc-test1
    if Equals(name, n"SCPKrausserBonusButton") { this.OnKrausserBonusClick(null); return true; }
    if Equals(name, n"SCPApplyButton") { this.OnApplyButtonClick(null); return true; }
    if Equals(name, n"SCPPreviewButton") { this.PreviewChosen(); return true; }
    if Equals(name, n"SCPCloseButton") { this.OnCloseButtonClick(null); return true; }
    if Equals(name, n"SCPBackButton") { this.OnBackButtonClick(null); return true; }
    if Equals(name, n"SCPRedoSkinButton") { this.OnRedoSkinClick(null); return true; }
    if Equals(name, n"SCPPrevPageButton") { this.OnPrevPageClick(null); return true; }
    if Equals(name, n"SCPNextPageButton") { this.OnNextPageClick(null); return true; }
    if Equals(name, n"SCPExtrasTierButton") { this.RunExtras(0); return true; }
    if Equals(name, n"SCPExtrasMinusButton") { this.RunExtras(1); return true; }
    if Equals(name, n"SCPExtrasPlusButton") { this.RunExtras(2); return true; }
    if Equals(name, n"SCPExtrasRestoreButton") { this.RunExtras(3); return true; }
    if Equals(name, n"SCPExtrasUndoButton") { this.RunExtras(4); return true; }
    if Equals(name, n"SCPExtrasRedoButton") { this.RunExtras(5); return true; }
    if Equals(name, n"SCPScopeTierButton") { this.QueueParts("up", "scope", "status.scope_working"); return true; }
    if Equals(name, n"SCPScopeRestoreButton") { this.QueueParts("down", "scope", "status.scope_restoring"); return true; }
    if Equals(name, n"SCPMuzzleTierButton") { this.QueueParts("up", "muzzle", "status.muzzle_working"); return true; }
    if Equals(name, n"SCPMuzzleRestoreButton") { this.QueueParts("down", "muzzle", "status.muzzle_restoring"); return true; }
    if Equals(name, n"SCPModsMaxButton") { this.QueueParts("up", "mods", "status.mods_working"); return true; }
    if Equals(name, n"SCPModsRestoreButton") { this.QueueParts("down", "mods", "status.mods_restoring"); return true; }
    if Equals(name, n"SCPMaxAllButton") { this.MaximizeAll(); return true; }
    if Equals(name, n"SCPRestoreAllButton") { this.RestoreAll(); return true; }
    return false;
  }

  // * розмір тексту SimpleButton доступний через GetRootWidget() -> GetWidgetByPathName(n"text")
  private func SetButtonFontSize(button: ref<SimpleButton>, size: Int32) -> Void {
    let root = button.GetRootWidget() as inkCompoundWidget;
    if !IsDefined(root) {
      return;
    }

    let label = root.GetWidgetByPathName(n"text") as inkText;
    if !IsDefined(label) {
      label = root.GetWidgetByPathName(n"label") as inkText;
    }

    if IsDefined(label) {
      label.SetFontSize(size);
      label.SetOverflowPolicy(textOverflowPolicy.DotsEnd);
    }
  }

  private func GetSelectionDescription(selection: ref<SCPSelectionService>) -> String {
    let description: String;

    if !IsDefined(selection) || !selection.HasSelection() {
      return SCPLocalization.Text("popup.selection_none");
    }

    // In scope mode the line names the SCOPE, not the gun - the gun's record id would be noise.
    if this.m_scopeMode {
      return SCPInventoryVariants.GetRecordDisplayName(this.m_scopeRecordId);
    }

    description = SCPLocalization.Text2("popup.selection", "model", selection.GetModelLabel(), "baseId", selection.GetBaseId());
    if selection.IsCrafted() {
      description += SCPLocalization.Text("popup.selection_crafted_suffix");
    }

    return description;
  }

  private func GetHintText(selection: ref<SCPSelectionService>) -> String {
    if this.m_scopeMode {
      return SCPLocalization.Text("popup.scope_hint");
    }
    return SCPLocalization.Text("popup.hint");
  }

  private func CreateInfoText(text: String) -> ref<inkText> {
    let widget = new inkText();
    widget.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    widget.SetFontStyle(n"Regular");
    widget.SetFontSize(24);
    widget.SetFitToContent(true);
    widget.SetText(text);
    return widget;
  }

  private func SetStatusText(text: String) -> Void {
    if IsDefined(this.m_statusText) {
      this.m_statusText.SetFontSize(26);
      this.m_statusText.SetTintColor(new HDRColor(1.0, 1.0, 1.0, 1.0));
      this.m_statusText.SetText(text);
    }
  }

  // A message the player must not miss (Gary, 29 Sep: the bonus button's "can't tell which look" line was
  // "barely noticeable"). Bigger and amber; the next ordinary status line puts the normal style back.
  private func SetStatusWarning(text: String) -> Void {
    if IsDefined(this.m_statusText) {
      this.m_statusText.SetFontSize(34);
      this.m_statusText.SetTintColor(new HDRColor(1.0, 0.75, 0.1, 1.0));
      this.m_statusText.SetText(text);
    }
  }

  private func IsWidgetWithinButton(widget: wref<inkWidget>, button: ref<SimpleButton>) -> Bool {
    let current = widget;
    let root: wref<inkWidget>;

    if !IsDefined(button) {
      return false;
    }

    root = button.GetRootWidget();
    while IsDefined(current) {
      if Equals(current, root) {
        return true;
      }

      current = current.GetParentWidget();
    }

    return false;
  }

  protected cb func OnVariantButtonClick(widget: wref<inkWidget>) {
    let selection = SCPSelectionService.Get();
    let bridgeState = SCPBridgeStateService.Get();
    let slot = 0;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("popup.empty_select_weapon"));
      if IsDefined(bridgeState) {
        bridgeState.SetBridgeActive(false);
      }
      this.CloseBy("no weapon selected");
      return;
    }

    while slot < ArraySize(this.m_cellButtons) {
      if this.IsWidgetWithinButton(widget, this.m_cellButtons[slot]) {
        this.PickSlot(slot);
        return;
      }
      slot += 1;
    }
  }

  // Shared by mouse click and the pad's Cross button.
  private func PickSlot(slot: Int32) -> Void {
    let variantIndex: Int32 = this.m_currentPage * this.GetPageSize() + slot;
    if slot < 0 || variantIndex >= ArraySize(this.m_allVariants) {
      return;
    }
    this.m_tabFocus = false;
    // 1.7.8-cwc-test1 COLOURS tab (PREVIEW): a preset is not a look - say where it is applied, select nothing
    if this.IsColourCell(variantIndex) {
      this.m_focusSlot = slot;
      // 1.7.9-test7: with CWC's functions there a preset can be picked and APPLIED like a look
      if SCPColourPresets.CanApply() {
        this.m_selectedIndex = variantIndex;
        this.RefreshGridPage();
      } else {
        this.RefreshFocus();
      }
      this.ColourCellNote(variantIndex);
      return;
    }

    this.m_focusSlot = slot;
    this.m_selectedIndex = variantIndex;
    this.RefreshGridPage();
    this.SetStatusText(SCPLocalization.Text1(this.m_scopeMode ? "status.selected_scope" : "status.selected_gun",
      "look", SCPLocalization.LookLabel(this.m_allVariants[variantIndex].label)));
  }

  // Preview the look the focus bar / mouse is ON, not the one that happens to be selected: pressing
  // Square (or R, or the PREVIEW button) while hovering a different skin used to show the selected one,
  // which made the preview useless for browsing (Gary, 18 Sep). Selection is left alone, so APPLY still
  // puts on the look you actually picked. Falls back to the selection when the focus is off the end of
  // a short last page.
  private func PreviewSelection() -> Void {
    this.PreviewAt(this.PreviewIndex());
  }

  // 1.7.10-test9 (Alfabarh, 9 Dec): the PREVIEW button pressed with the MOUSE (or the stick cursor + Cross) shows
  // the SELECTED look. On its way from the picked cell to the button the cursor crosses other cells, and each
  // hover moved the focus bar, so the button showed whichever cell the cursor last passed over. Square / R keep
  // the hover-browse preview above (PreviewSelection). Nothing selected yet: the focused cell, as before.
  private func PreviewChosen() -> Void {
    if this.m_selectedIndex >= 0 && this.m_selectedIndex < ArraySize(this.m_allVariants) {
      // the picker comes back from the 3D preview with the focus bar on the look that was shown
      let slot: Int32 = this.m_selectedIndex - this.m_currentPage * this.GetPageSize();
      if slot >= 0 && slot < this.SlotsOnPage() {
        this.m_focusSlot = slot;
      }
      this.PreviewAt(this.m_selectedIndex);
      return;
    }
    this.PreviewSelection();
  }

  private func PreviewAt(index: Int32) -> Void {
    if index < 0 {
      this.SetStatusText(SCPLocalization.Text("status.pick_before_preview"));
      return;
    }
    if this.IsColourCell(index) {
      // 1.7.10-test13: the 3D colour preview (ShowColourPreviewFor, test2) does not ship in 1.7.10 - the old note, as 1.7.9
      this.ColourCellNote(index);
      return;
    }
    this.ShowPreviewFor(this.m_allVariants[index]);
  }

  // 1.7.10-test2 (MEASURE build, docs\RESEARCH-1.7.10-preview-icons.md A): PREVIEW on a COLOURS cell. Lua makes a
  // temporary copy of the gun, paints the COPY with the preset through CWC's own functions, shows it in 3D and deletes
  // the copy (and its CWC rows) when the preview closes; the picker then opens again on the same cell. The real gun is
  // not touched. Without CWC's apply functions: the old note (no 3D preview).
  private func ShowColourPreviewFor(index: Int32) -> Void {
    let selection = SCPSelectionService.Get();
    let cell: ref<SCPVariantOption> = this.m_allVariants[index];
    if this.m_scpClosing {
      return;
    }
    if !SCPColourPresets.CanApply() || !IsDefined(selection) || !selection.HasSelection()
        || !IsDefined(selection.GetItemModeController()) {
      this.ColourCellNote(index);
      return;
    }
    selection.SaveResume(this.m_selectedIndex, this.m_currentPage, this.m_focusSlot);
    selection.SetResumeScope("");
    if SCPCommandBridge.QueueColourPreview(selection.GetItemKey(), selection.GetBaseId(), cell.presetName) {
      SCPExtras.Log("[colour preview] PREVIEW pressed on preset " + cell.presetName + " (" + selection.GetBaseId() + ")");
      this.m_commandQueued = true;
      this.CloseBy("colour PREVIEW");
      return;
    }
    selection.ClearResume();
    this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
  }

  private func PreviewIndex() -> Int32 {
    let index: Int32 = this.m_currentPage * this.GetPageSize() + this.m_focusSlot;
    if this.m_focusSlot < 0 || index >= ArraySize(this.m_allVariants) {
      index = this.m_selectedIndex;
    }
    if index < 0 || index >= ArraySize(this.m_allVariants) {
      return -1;
    }
    return index;
  }

  protected cb func OnPreviewButtonClick(widget: wref<inkWidget>) {
    this.PreviewChosen();
  }

  // Cells that exist on the current page (the last page can be short).
  private func SlotsOnPage() -> Int32 {
    let remaining: Int32 = ArraySize(this.m_allVariants) - this.m_currentPage * this.GetPageSize();
    return Min(remaining, this.GetPageSize());
  }

  private func MoveFocus(dx: Int32, dy: Int32) -> Void {
    let columns: Int32 = this.GetGridColumns();
    let slots: Int32 = this.SlotsOnPage();
    // 1.7.8-cwc-test1: on the tab strip left / right switch tabs, down goes back to the grid
    if this.m_tabFocus {
      if dx != 0 {
        this.SwitchTab(this.m_tab + dx);
      } else {
        if dy > 0 {
          this.m_tabFocus = false;
        }
      }
      this.RefreshFocus();
      return;
    }
    if slots <= 0 {
      return;
    }

    let row: Int32 = this.m_focusSlot / columns;
    let col: Int32 = this.m_focusSlot % columns;
    let target: Int32 = (row + dy) * columns + (col + dx);

    // up from the top row: onto the tab strip (when there is one)
    if dy < 0 && row + dy < 0 && this.HasTabs() {
      this.m_tabFocus = true;
      this.RefreshFocus();
      return;
    }

    // Stepping off the left or right edge turns the page, so the D-pad alone can
    // reach every look.
    if dx != 0 && (col + dx < 0 || col + dx >= columns || target >= slots) {
      if dx > 0 && this.m_currentPage < this.m_pageCount - 1 {
        this.m_currentPage += 1;
        this.m_focusSlot = 0;
        this.RefreshGridPage();
      } else {
        if dx < 0 && this.m_currentPage > 0 {
          this.m_currentPage -= 1;
          this.m_focusSlot = this.SlotsOnPage() - 1;
          this.RefreshGridPage();
        }
      }
      return;
    }

    if target < 0 || target >= slots {
      return;
    }

    this.m_focusSlot = target;
    this.RefreshFocus();
  }

  private func RefreshFocus() -> Void {
    let slots: Int32 = this.SlotsOnPage();
    if this.m_focusSlot >= slots {
      this.m_focusSlot = Max(slots - 1, 0);
    }

    let i: Int32 = 0;
    while i < ArraySize(this.m_cellFocusBars) {
      this.m_cellFocusBars[i].SetVisible(i == this.m_focusSlot && i < slots && !this.m_tabFocus);
      i += 1;
    }
    this.RefreshTabStrip();
  }

  protected cb func OnCellHoverOver(evt: ref<inkPointerEvent>) -> Bool {
    let slot: Int32 = 0;
    while slot < ArraySize(this.m_cellButtons) {
      if this.IsWidgetWithinButton(evt.GetTarget(), this.m_cellButtons[slot]) {
        this.m_focusSlot = slot;
        this.m_tabFocus = false;
        this.RefreshFocus();
        return false;
      }
      slot += 1;
    }
    return false;
  }

  // InMenuPopup treats "proceed" as confirm-and-close. On a gamepad Cross fires
  // "proceed", so every press closed the picker. Handle the pad here first and hand
  // everything else (Circle, i.e. cancel) to the base class.
  protected cb func OnGlobalReleaseInput(evt: ref<inkPointerEvent>) -> Bool {
    if this.m_scpClosing {
      return false;               // on its way out: one close is enough (see Close)
    }
    // 1.7.5-test4: Esc / B let go in the first half second is the release of the key that closed the 3D preview
    // (which reopens this picker at once), not a request to close the picker during its fade-in. See m_scpOpenTime.
    if !evt.IsHandled() && evt.IsAction(n"cancel") && SCPInventoryPopup.Now() - this.m_scpOpenTime < 0.5 {
      SCPPickerLog.Line(this.m_scpGen, "Esc / back let go in the first half second - ignored (the key that closed the preview)");
      evt.Handle();
      return true;
    }
    if evt.IsHandled() || !this.IsTopPopup() {
      return this.ScpBaseRelease(evt);
    }

    if evt.IsAction(n"proceed") || evt.IsAction(n"select") {
      if !this.PressHoveredButton() {
        if this.m_tabFocus {
          this.m_tabFocus = false;       // 1.7.8-cwc-test1: Cross on the tab strip = back down to the grid
          this.RefreshFocus();
        } else {
          this.PickSlot(this.m_focusSlot);
        }
      }
      evt.Handle();
      return true;
    }
    // Pad buttons are named differently inside a popup than in the inventory menu, and only the
    // popup names arrive here (r6\config\inputContexts.xml: a popup gets the UIMenuShared context,
    // not UIMenu). Square is "secondaryAction" -> action2_popup, Triangle is "call" -> call_popup;
    // "preview_item" and "activate_secondary" are UIMenu-only, so both were dead on a pad (18 Sep).
    // The UIMenu names are kept as a harmless fallback.
    if evt.IsAction(n"call") || evt.IsAction(n"activate_secondary") {
      this.OnApplyButtonClick(null);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"secondaryAction") || evt.IsAction(n"preview_item") {
      this.PreviewSelection();
      evt.Handle();
      return true;
    }
    // L3 / Backspace: the Krausser bonus button (see BuildFooter).
    if evt.IsAction(n"popup_goto_messenger") && this.m_bonusAvailable && !this.m_upgradesHidden {
      this.OnKrausserBonusClick(null);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"navigate_left") {
      this.MoveFocus(-1, 0);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"navigate_right") {
      this.MoveFocus(1, 0);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"navigate_up") {
      this.MoveFocus(0, -1);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"navigate_down") {
      this.MoveFocus(0, 1);
      evt.Handle();
      return true;
    }
    // Pages are L2/R2, not L1/R1 (Gary, 21 Sep). L1/R1 are also the hub menu's tab buttons
    // (prior_menu/next_menu), so pressing them turned the page AND flipped the inventory to the next
    // tab behind the picker; blocking the tab bar from a wrap of MenuHubGameController.OnButtonRelease
    // did not work (the tab switch is native). left_trigger/right_trigger did nothing in the popup and
    // their glyphs read "[INVALID INPUT]"; sub_option_switch_* is the popup context's own L2/R2 pair
    // (r6\config\inputContexts.xml, UINotifications). Listen for ONE name per button - a press sends an
    // event per mapped action, so matching two names would turn two pages at once.
    // In game (21 Sep): Q/E - the keyboard half of this pair - work; the pad triggers never arrive in
    // the popup (possibly Gary's DualSense trigger tooling, unconfirmed). So no glyphs - on a pad they
    // would advertise L2/R2 that do nothing - and the instructions say Q/E; pads page with the D-pad.
    // Next thing to try for the pad: listen on PRESS (a global OnPostOnPress callback), not release.
    if evt.IsAction(n"sub_option_switch_prev") {
      this.OnPrevPageClick(null);
      evt.Handle();
      return true;
    }
    if evt.IsAction(n"sub_option_switch_next") {
      this.OnNextPageClick(null);
      evt.Handle();
      return true;
    }

    return this.ScpBaseRelease(evt);
  }

  // The base class closes on Esc / B (its close action); label that close for the trace, nothing else changes.
  private func ScpBaseRelease(evt: ref<inkPointerEvent>) -> Bool {
    let result: Bool;
    if !evt.IsHandled() && evt.IsAction(this.m_closeAction) {
      this.m_scpCloseBy = "Esc / back key (" + NameToString(this.m_closeAction) + ")";
    }
    result = super.OnGlobalReleaseInput(evt);
    if !this.m_scpClosing {
      this.m_scpCloseBy = "";     // the key did not close it (not the top popup) - do not label a later close
    }
    return result;
  }

  private func ApplyResume() -> Void {
    let selection = SCPSelectionService.Get();
    if !IsDefined(selection) || !selection.HasResume() {
      return;
    }

    let index: Int32 = selection.GetResumeIndex();
    let page: Int32 = selection.GetResumePage();
    let focus: Int32 = selection.GetResumeFocus();
    selection.ClearResume();

    if page < 0 || page >= this.m_pageCount {
      return;
    }

    this.m_currentPage = page;
    // The focus bar goes back where it was, even when nothing is selected - a preview of a look you
    // were only hovering over must not move the focus or invent a selection.
    if focus >= 0 && page * this.GetPageSize() + focus < ArraySize(this.m_allVariants) {
      this.m_focusSlot = focus;
    }
    if index < 0 || index >= ArraySize(this.m_allVariants) {
      this.RefreshGridPage();
      return;
    }
    this.m_selectedIndex = index;
    this.RefreshGridPage();
    this.SetStatusText(SCPLocalization.Text1(this.m_scopeMode ? "status.selected_again_scope" : "status.selected_again_gun",
      "look", SCPLocalization.LookLabel(this.m_allVariants[index].label)));
  }

  private func ShowPreviewFor(variant: ref<SCPVariantOption>) -> Void {
    let selection = SCPSelectionService.Get();
    let itemMode: wref<InventoryItemModeLogicController>;

    if this.m_scpClosing {
      return;     // a click during the fade-out (see Close)
    }
    if IsDefined(selection) {
      itemMode = selection.GetItemModeController();
    }

    // Preferred path: hand over to the inventory screen, which can show the preview.
    if IsDefined(itemMode) {
      // Selection and focus are saved separately so the picker comes back with the focus bar still on
      // the look that was previewed, and the selection untouched.
      selection.SaveResume(this.m_selectedIndex, this.m_currentPage, this.m_focusSlot);
      // Scope mode: remember to come back to the SCOPE picker (SCPOpenPicker), and preview the scope.
      selection.SetResumeScope(this.m_scopeMode ? this.m_scopeRecordId : "");
      // Scope mode: Lua makes a temporary gun wearing this look, then the inventory shows it (or reopens
      // this picker if it could not). See InventoryItemModeLogicController.SCPShowScopePreviewItem.
      if this.m_scopeMode {
        if SCPCommandBridge.QueueScopePreview(selection.GetItemKey(), selection.GetBaseId(), variant.id, variant.label) {
          this.m_commandQueued = true;
          this.CloseBy("scope PREVIEW");
          return;
        }
        selection.ClearResume();
        selection.SetResumeScope("");
        this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
        return;
      }
      if itemMode.SCPShowPreview(variant.id, SCPLocalization.LookLabel(variant.label)) {
        this.m_commandQueued = false;
        this.CloseBy("PREVIEW");
        return;
      }
      selection.ClearResume();
      selection.SetResumeScope("");
    }

    this.SetStatusText(SCPLocalization.Text1("status.selected_no_preview", "look", SCPLocalization.LookLabel(variant.label)));
  }

  protected cb func OnApplyButtonClick(widget: wref<inkWidget>) {
    let selection = SCPSelectionService.Get();
    if this.m_scpClosing {
      return;     // a click during the fade-out: the picker is already going (see Close)
    }
    if IsDefined(selection) {
      selection.TakeReopenStatus();   // only the Krausser button reopens the picker after its swap
    }

    if this.m_selectedIndex < 0 || this.m_selectedIndex >= ArraySize(this.m_allVariants) {
      this.SetStatusText(SCPLocalization.Text(this.OnColoursTab() ? "status.colours_tab" : "status.pick_before_apply"));
      return;
    }
    if this.IsColourCell(this.m_selectedIndex) {
      this.ApplyColourPreset(this.m_allVariants[this.m_selectedIndex]);
      return;
    }

    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("popup.empty_select_weapon"));
      return;
    }

    // Upgrades-only picker: its one cell is the look the gun already wears - nothing to swap (and a quest gun must not).
    if this.m_upgradesOnly && !this.m_scopeMode {
      this.SetStatusText(SCPLocalization.Text(this.UpgradesOnlyStatusKey()));
      return;
    }

    let variant = this.m_allVariants[this.m_selectedIndex];

    // keep the weapon list on the tab it is on (melee / ranged) through the swap
    let itemMode: wref<InventoryItemModeLogicController> = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPRememberFilter(!this.m_scopeMode);
    }

    // Scopes go down their own command: there is no seed to pin, the gun itself is not replaced,
    // and the look's name has to travel with it for the status line.
    if this.m_scopeMode {
      if SCPCommandBridge.QueueScopeSwap(selection.GetItemKey(), selection.GetBaseId(), variant.id, variant.label) {
        this.m_commandQueued = true;
        this.CloseBy("APPLY (scope)");
      } else {
        this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
      }
      return;
    }

    // a gun with the Krausser bonus keeps it through a skin change
    let targetId: String = SCPInventoryVariants.KeepBonusLook(selection.GetBaseId(), variant.id);
    // 1.7.5-test8: the "Original" cell of a Give 'Em Guns gun goes back to that copy in the look it had (saved seed),
    // exactly like RESTORE DEFAULT
    let gegSeed: Uint32 = SCPModdedLooks.GegOriginalSeed(selection.GetItemId(), selection.GetBaseId(), targetId);
    if gegSeed != 0u {
      SCPSwapSignal.NoteNextReason(n"look");     // 1.7.8-cwc-test1 public signal: what the next gun swap is for
      if SCPCommandBridge.QueueSwapSeed(selection.GetItemKey(), selection.GetBaseId(), targetId, gegSeed) {
        this.m_commandQueued = true;
        this.CloseBy("APPLY (Give 'Em Guns original)");
      } else {
        this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
      }
      return;
    }
    this.NoteWornLookBeforeSwap("");
    SCPSwapSignal.NoteNextReason(n"look");       // 1.7.8-cwc-test1 public signal
    if SCPCommandBridge.QueueSwap(selection.GetItemKey(), selection.GetBaseId(), targetId, variant.seed) {
      this.m_commandQueued = true;
      this.CloseBy("APPLY");
    } else {
      this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
    }
  }

  protected cb func OnPrevPageClick(widget: wref<inkWidget>) {
    if this.m_currentPage <= 0 {
      return;
    }

    this.m_currentPage -= 1;
    this.RefreshGridPage();
  }

  protected cb func OnNextPageClick(widget: wref<inkWidget>) {
    if this.m_currentPage >= this.m_pageCount - 1 {
      return;
    }

    this.m_currentPage += 1;
    this.RefreshGridPage();
  }

  // UNDO SKIN / REDO SKIN (1.5.0). The picker STAYS OPEN, the same way as the Krausser bonus (test14 passed): Lua
  // swaps the gun to the look it remembered (record + seed), SCPAfterSwap moves the selection to the new gun and
  // calls SCPBonusSwapDone, which redraws this picker in place. Lua keeps the last 6 per gun until the game quits.
  protected cb func OnBackButtonClick(widget: wref<inkWidget>) {
    this.StepSkin(false);
  }

  protected cb func OnRedoSkinClick(widget: wref<inkWidget>) {
    this.StepSkin(true);
  }

  private func StepSkin(redo: Bool) -> Void {
    let selection = SCPSelectionService.Get();
    let bridgeState = SCPBridgeStateService.Get();
    let left: Int32;
    let sent: Bool;

    if !IsDefined(selection) || !selection.HasSelection() {
      this.SetStatusText(SCPLocalization.Text("status.select_weapon_first"));
      return;
    }
    if this.m_bonusPending {
      return;      // one swap at a time (also stops the double fire of a click + Cross on the same button)
    }
    if IsDefined(bridgeState) {
      left = redo ? bridgeState.SkinRedoCount(selection.GetItemKey()) : bridgeState.SkinUndoCount(selection.GetItemKey());
    }
    if left <= 0 {
      this.SetStatusText(SCPLocalization.Text(redo ? "status.skin_redo_none" : "status.skin_undo_none"));
      return;
    }

    let itemMode: wref<InventoryItemModeLogicController> = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPRememberFilter(true);
    }
    selection.SetReopenAfterSwap(redo ? "status.skin_redone" : "status.skin_undone");
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);   // Lua turns it off after each command it takes
    }
    if redo {
      sent = SCPCommandBridge.QueueForward(selection.GetItemKey(), selection.GetBaseId());
    } else {
      sent = SCPCommandBridge.QueueBack(selection.GetItemKey(), selection.GetBaseId());
    }
    if sent {
      this.m_bonusPending = true;
      this.m_commandQueued = true;    // closing the picker mid-swap must not switch the bridge off before Lua reads it
      this.SetStatusText(SCPLocalization.Text(redo ? "status.skin_redoing" : "status.skin_undoing"));
    } else {
      selection.TakeReopenStatus();   // nothing was sent - no reopen later
      this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
    }
  }

  // Lua could not undo / redo (SCPBridgeStateService.SkinStepFailed): no swap is coming, so stop waiting.
  public func SCPSkinStepFailed() -> Void {
    let bridgeState = SCPBridgeStateService.Get();
    this.m_bonusPending = false;
    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);
    }
    this.SetStatusWarning(SCPLocalization.Text("status.skin_step_failed"));
  }

  // A look that belongs to an iconic weapon: one of our records borrowing it (scpLookFrom), or an iconic's own
  // record (the "Original" cell). An iconic gun wearing a plain look (Psalm in Military 1) is not one.
  // The game's own inventory picture of a record, found the way the inventory finds it
  // (UIInventoryItemsManager.ResolveItemIconName: iconPath, else the name resolver). Only for the upgrades-only
  // picker's one cell (Johnny's Malorian, La Chingona Dorada...), whose guns have no render of ours.
  // The game's own picture stands in for a missing render on a weapon look - not for scopes, and not for a
  // "(random)" look, whose record has no one look to show.
  private func CanUseGameIcon(variantIndex: Int32) -> Bool {
    if this.m_scopeMode || variantIndex < 0 || variantIndex >= ArraySize(this.m_allVariants) {
      return false;
    }
    return this.m_upgradesOnly || !StrContains(this.m_allVariants[variantIndex].label, "(random)");
  }

  // A look's pinned inventory icon already chooses a native picture where one exists.
  // Never prefer a generic weapon silhouette over a look-specific render of ours.
  private func ApplyNativeGameIcon(variantId: String, image: ref<inkImage>) -> Bool {
    let id: TweakDBID = TDBID.Create(variantId);
    let rec: wref<Item_Record> = TweakDBInterface.GetItemRecord(id);
    if !IsDefined(rec) || !IsDefined(image) {
      return false;
    }
    let iconName: String = TweakDBInterface.GetString(id + t".scpInvIcon", "");
    if StrLen(iconName) == 0 {
      iconName = TweakDBInterface.GetString(id + t".iconPath", "");
    }
    // Real original items may use the native computed icon name instead of a flat.
    if StrLen(iconName) == 0 && !StrBeginsWith(variantId, "Items.SCP") {
      iconName = UIInventoryItemsManager.ResolveItemIconName(id, rec, GetPlayer(GetGameInstance()));
    }
    if StrLen(iconName) == 0 {
      return false;
    }
    let icon: wref<UIIcon_Record> = TweakDBInterface.GetUIIconRecord(TDBID.Create(iconName));
    if !IsDefined(icon) && !StrBeginsWith(iconName, "UIIcon.") {
      icon = TweakDBInterface.GetUIIconRecord(TDBID.Create("UIIcon." + iconName));
    }
    if !IsDefined(icon) || !ResRef.IsValid(icon.AtlasResourcePath()) || Equals(icon.AtlasPartName(), n"") {
      return false;
    }
    // Resource identity, not a weapon/appearance mapping. Keep our higher-resolution
    // picker renders for pictures outside the base game's known item atlases.
    let hash: Uint64 = ResRef.GetHash(icon.AtlasResourcePath());
    if !(hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons0.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons1.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons2.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons3.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons4.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons5.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons6.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons7.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons8.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons9.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons10.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons11.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons12.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons13.inkatlas") ||
          hash == ResRef.GetHash(r"base\\gameplay\\gui\\common\\icons\\items\\item_icons14.inkatlas")) {
      return false;
    }
    image.SetAtlasResource(icon.AtlasResourcePath());
    image.SetTexturePart(icon.AtlasPartName());
    return true;
  }

  private func ApplyGameIcon(variantId: String, image: ref<inkImage>) -> Bool {
    let id: TweakDBID = TDBID.Create(variantId);
    let rec: wref<Item_Record> = TweakDBInterface.GetItemRecord(id);
    if !IsDefined(rec) || !IsDefined(image) {
      return false;
    }
    let iconName: String = UIInventoryItemsManager.ResolveItemIconName(id, rec, GetPlayer(GetGameInstance()));
    if StrLen(iconName) == 0 {
      return false;
    }
    let icon: wref<UIIcon_Record> = TweakDBInterface.GetUIIconRecord(TDBID.Create(iconName));
    if !IsDefined(icon) && !StrBeginsWith(iconName, "UIIcon.") {
      // a record's own iconPath is the bare name (the inventory adds "UIIcon.")
      icon = TweakDBInterface.GetUIIconRecord(TDBID.Create("UIIcon." + iconName));
    }
    if !IsDefined(icon) || !ResRef.IsValid(icon.AtlasResourcePath()) {
      return false;
    }
    image.SetAtlasResource(icon.AtlasResourcePath());
    image.SetTexturePart(icon.AtlasPartName());
    return true;
  }

  private func IsIconicLook(variantId: String) -> Bool {
    if StrLen(TweakDBInterface.GetString(TDBID.Create(variantId + ".scpLookFrom"), "")) > 0 {
      return true;
    }
    return !SCPInventoryVariants.BeginsWith(variantId, "Items.SCP")
      && SCPVariantFamilyResolver.IsIconicWeapon(TDBID.Create(variantId));
  }

  private func AnyLookTakesBonus() -> Bool {
    let i: Int32 = 0;
    while i < ArraySize(this.m_everyLook) {
      if StrLen(SCPInventoryVariants.KrausserTwinFor(this.m_everyLook[i].id)) > 0 {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // The record for a picker cell with the bonus as wanted: the cell's own record if it already matches,
  // otherwise its twin. "" = that look cannot have it that way.
  private func LookWithBonus(cellId: String, wantBonus: Bool) -> String {
    let twin: String = SCPInventoryVariants.KrausserTwinFor(cellId);
    if StrLen(twin) == 0 {
      return "";
    }
    let twinHasBonus: Bool = SCPKrausserTwins.TwinAddsBonus(twin);
    if (twinHasBonus && wantBonus) || (!twinHasBonus && !wantBonus) {
      return twin;
    }
    return cellId;
  }

  // 1.7.7: before a gun's FIRST skin change, tell the extras system which look it wears (SCPExtrasSystem.NoteWornLook),
  // so RESTORE DEFAULT can keep a Krausser bonus later. lookHint = the look when the caller knows it; otherwise the game
  // is asked (it only answers for a gun in V's hands) and a record with one look can only wear that one.
  private func NoteWornLookBeforeSwap(lookHint: String) -> Void {
    let selection = SCPSelectionService.Get();
    let extras = SCPExtrasSystem.Get(GetGameInstance());
    let look: String = lookHint;
    if !IsDefined(selection) || !IsDefined(extras) || !selection.HasSelection() {
      return;
    }
    if StrLen(look) == 0 {
      look = selection.GetWornLook();
      if Equals(look, "None") {
        look = "";
      }
    }
    if StrLen(look) == 0 {
      let only: String = SCPInventoryVariants.OnlyPinnedLookOf(selection.GetBaseId());
      if StrLen(only) > 0 {
        look = SCPInventoryVariants.PinnedAppearance(only);
      }
    }
    extras.NoteWornLook(selection.GetItemId(), look);
  }

  // The bonus version of the cell whose look the game says the gun wears ("" if none matches).
  private func TwinForWornLook(look: String) -> String {
    let i: Int32 = 0;
    if StrLen(look) == 0 {
      return "";
    }
    while i < ArraySize(this.m_everyLook) {
      if StrCmp(SCPInventoryVariants.PinnedAppearance(this.m_everyLook[i].id), look) == 0 {
        return this.LookWithBonus(this.m_everyLook[i].id, true);
      }
      i += 1;
    }
    return "";
  }

  // r6\storages\shared\SkinChangerPlus.bonus.txt, rewritten each time the picker opens: what the button
  // will do and why. Whether GetItemAppearance answers for a gun in the inventory is not proven yet.
  private func BonusLog(baseId: String) -> Void {
    let service = SCPStorageService.Get();
    let storage: ref<SCPStorage>;
    let file: ref<SCPStorageFile>;
    if !IsDefined(service) {
      return;
    }
    storage = service.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.bonus.txt");
    if !IsDefined(file) {
      return;
    }
    file.WriteText("gun record: " + baseId + "\n"
      + "button shown: " + ToString(this.m_bonusAvailable) + "\n"
      + "has bonus now: " + ToString(this.m_hasBonus) + "\n"
      + "look the game reports: " + this.m_wornLook + "\n"
      + "button target: " + this.m_krausserTwin + "\n", SCPStorageWriteMode.Truncate);
  }

  // ADD / REMOVE KRAUSSER BONUS: the gun's CURRENT look with the bonus flipped - never a different look,
  // whatever is selected in the grid (Gary, 29 Sep: a stray click changed the skin). Same tier and
  // attachments - it is an ordinary swap.
  protected cb func OnKrausserBonusClick(widget: wref<inkWidget>) {
    let selection = SCPSelectionService.Get();

    if !IsDefined(selection) || !selection.HasSelection() {
      return;
    }

    if StrLen(this.m_krausserTwin) == 0 {
      // a gun the game gave a random look, and the game did not say which: we cannot keep that look
      this.SetStatusWarning(SCPLocalization.Text("status.bonus_unknown_look"));
      return;
    }

    let itemMode: wref<InventoryItemModeLogicController> = selection.GetItemModeController();
    if IsDefined(itemMode) {
      itemMode.SCPRememberFilter(true);
    }

    if this.m_bonusPending {
      return;      // one swap at a time
    }
    // The picker STAYS OPEN (Gary, 2 Oct): the swap runs behind it and, when Lua reports it finished
    // (SCPAfterSwap, last signal), SCPBonusSwapDone updates this popup in place. If the popup was closed
    // meanwhile, the flag reopens it instead (the old behaviour).
    selection.SetReopenAfterSwap(this.m_hasBonus ? "status.bonus_removed" : "status.bonus_added");
    let bridgeState = SCPBridgeStateService.Get();
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);   // Lua turns it off after each command it takes
    }
    this.NoteWornLookBeforeSwap(SCPInventoryVariants.PinnedAppearance(this.m_krausserTwin));   // the button never changes the look
    SCPSwapSignal.NoteNextReason(n"krausser");   // 1.7.8-cwc-test1 public signal
    if SCPCommandBridge.QueueSwap(selection.GetItemKey(), selection.GetBaseId(), this.m_krausserTwin, 0) {
      this.m_bonusPending = true;
      this.m_commandQueued = true;    // closing the picker mid-swap must not switch the bridge off before Lua reads it
      this.SetStatusText(SCPLocalization.Text(this.m_hasBonus ? "status.bonus_removing" : "status.bonus_adding"));
    } else {
      selection.TakeReopenStatus();   // nothing was sent - no reopen later
      this.SetStatusText(SCPLocalization.Text("popup.status_send_failed"));
    }
  }

  // The Krausser swap finished while this picker was open: the selection already points at the new gun
  // (SCPAfterSwap ran SCPAttachSkinButton first). Work the button out again, flip its text, say what happened.
  public func SCPBonusSwapDone(statusKey: String) -> Void {
    let selection = SCPSelectionService.Get();
    let bridgeState = SCPBridgeStateService.Get();
    this.m_bonusPending = false;
    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(true);   // ready for the next command from this picker
    }
    if IsDefined(selection) && selection.HasSelection() {
      this.m_krausserTwin = SCPInventoryVariants.KrausserTwinFor(selection.GetBaseId());
      this.m_hasBonus = StrLen(this.m_krausserTwin) > 0 && !SCPKrausserTwins.TwinAddsBonus(this.m_krausserTwin);
      if IsDefined(this.m_bonusButton) {
        this.m_bonusButton.SetText(SCPLocalization.Text(this.m_hasBonus ? "button.bonus_remove" : "button.bonus_add"));
      }
    }
    if Equals(statusKey, "status.parts_result") {
      // the attachment / mod buttons: the line says what actually happened (Lua left the counts in SCPExtrasSystem)
      let extras = SCPExtrasSystem.Get(GetGameInstance());
      if IsDefined(extras) {
        this.SetStatusText(extras.PartsStatus());
      }
      // Redraw the gun's column once more now that the LAST part is swapped: after MAXIMIZE ALL the tier icon kept
      // the old tier until the page was left (Gary, 4 Oct) - TIER 5++ redrew it, then the part swaps came after.
      let itemMode: wref<InventoryItemModeLogicController> = IsDefined(selection) ? selection.GetItemModeController() : null;
      if IsDefined(itemMode) {
        itemMode.SCPAfterExtras();
      }
    } else {
      if StrLen(statusKey) > 0 {
        if SCPHiddenSights.IsWarningNote(statusKey) {
          this.SetStatusWarning(SCPLocalization.Text(statusKey));
          SCPExtras.Log("built-in sight note shown (picker open): " + statusKey);
        } else {
          this.SetStatusText(SCPLocalization.Text(statusKey));
        }
      }
    }
    this.RefreshExtrasCount();
    this.RefreshGridPage();      // UNDO SKIN / REDO SKIN changed the look: move the highlight to it
  }

  protected cb func OnCloseButtonClick(widget: wref<inkWidget>) {
    let bridgeState = SCPBridgeStateService.Get();

    if this.m_scpClosing {
      return;     // already closing (APPLY / PREVIEW sent a command, or a double click): leave the bridge as it is
    }
    this.m_commandQueued = false;
    if IsDefined(bridgeState) {
      bridgeState.SetBridgeActive(false);
    }

    this.CloseBy("CLOSE button");
  }
}

class SCPMessagePopup extends InMenuPopup {
  private let m_content: ref<InMenuPopupContent>;
  private let m_message: String;

  public func SetMessage(message: String) -> Void {
    this.m_message = message;
  }

  protected cb func OnCreate() {
    let content: ref<InMenuPopupContent>;
    let closeButton: ref<SimpleButton>;
    let messageText: ref<inkText>;
    let container: wref<inkCompoundWidget>;

    super.OnCreate();

    content = InMenuPopupContent.Create();
    content.SetTitle(SCPLocalization.Text("popup.title"));
    content.Reparent(this);
    this.m_content = content;
    container = content.GetContainerWidget();
    container.SetFitToContent(true);

    messageText = new inkText();
    messageText.SetName(n"SCPMessageText");
    messageText.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    messageText.SetFontStyle(n"Medium");
    messageText.SetFontSize(32);
    messageText.SetFitToContent(true);
    messageText.SetMargin(inkMargin(0.0, 0.0, 0.0, 18.0));
    messageText.SetText(this.m_message);
    messageText.Reparent(container);

    closeButton = SimpleButton.Create();
    closeButton.SetText(SCPLocalization.Text("button.close"));
    closeButton.SetWidth(120.0);
    closeButton.RegisterToCallback(n"OnBtnClick", this, n"OnMessageCloseClick");
    closeButton.Reparent(container, this.GetGameController());
  }

  protected cb func OnMessageCloseClick(widget: wref<inkWidget>) {
    this.Close();
  }
}

