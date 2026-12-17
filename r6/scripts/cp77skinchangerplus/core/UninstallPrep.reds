// PREPARE TO UNINSTALL (1.7.5, DarkNbMv 4 Nov: re-skinned guns still vanished after "set back to original").
//
// Why it is needed: a re-skinned gun is a NEW item on one of our records (Items.SCP_ / SCPB_ / SCPK_ / SCPN_ / SCPI_ /
// SCPJ*_<game record>__<look>). Those records only exist while this mod is installed, so the game deletes such items
// when the mod is removed. Picking a look in the picker - even the one that matches the factory look - always gives one
// of our records, and a Krausser bonus is one of our records too. Only the game's own record is safe.
//
// What it does: one switch in Mod Settings (optional - without Mod Settings this file adds nothing visible). Turn it on,
// press Apply in a loaded game, confirm -> the Lua side (uninstall.lua) walks the backpack and, when V is near it, the
// stash: every gun on one of our records goes back to its game record (SCPInventoryVariants.VanillaIdFor), with the
// original look's seed where SCPExtrasSystem saved one; the Krausser bonus is dropped; mods sitting in our added mod
// slots (AttachmentSlots.SCP_ExtraMod*) go to the backpack; scopes on our look records go back to the game's scope.
// Lua reports the counts through Finish(), which shows the result.
// 1.7.9-test12 (jriftee, Nexus: the switch did nothing for him - we promised a button and clear messages): three ways
// in - the picker's PREPARE TO UNINSTALL button, the Mod Settings switch (both through SCPUninstallService.Ask, same
// Confirm popup), and GetMod("SkinChangerPlus").prepare_uninstall() in the CET console. No silent exit any more: no
// menu to show a popup on -> HUD line; CET not running -> says so. After Confirm: "Working on N items" until the
// result; the result says how many items a fresh scan still finds on this mod's records. Log:
// r6\storages\shared\SkinChangerPlus.uninstall.txt.
//
// Mod Settings pattern: the one Gary's other mods already use safely (Glamdoc Skin Unlocker / More Weapon Loadouts) -
// a switch, confirmed with the game's own Confirm/Cancel popup, switched off again only from the popup's close callback
// (never from inside Mod Settings' Apply). Everything that names Mod Settings is compiled only when it is installed.


public class SCPUninstallService extends ScriptableService {
  private let m_requested: Bool;
  private let m_running: Bool;
  // 1.7.9-test12 (jriftee, Nexus: pressed it, nothing happened): the Confirm popup lives here now, so the picker's
  // PREPARE TO UNINSTALL button and the Mod Settings switch share it, and every step says something.
  private let m_askToken: ref<inkGameNotificationToken>;
  private let m_askStage: Int32;                              // 1 = Confirm/Cancel open, 0 = an OK-only message
  private let m_workToken: ref<inkGameNotificationToken>;     // "Working on N items..." until the result replaces it
  private let m_controller: wref<worlduiIGameController>;     // where the popups go (the picker's menu / Mod Settings)
  // 1.7.9-test14 - ROOT CAUSE of "no popup" (test12 2nd run, test13): the game's GenericMessageNotification listens to
  // EVERY key / button press while it is open (RegisterToGlobalInputCallback 'OnPostOnPress' in its OnInitialize, game
  // script genericMessageNotification.script) and closes as CONFIRM on a 'proceed' press. Opened INSIDE the press that
  // asked (picker button / Mod Settings APPLY), it was initialised before that press finished, received the same press
  // and closed itself as Confirm (test13 log: "result 1" with no player input). The first popup of a session loads its
  // widget asynchronously, so it opened a moment later and survived - which is why test12's first run behaved.
  // (test13's "same frame / 0 s" came from the game clock, which stops in menus - see test15 below.)
  // Fix: the popup is never opened from inside the press; Ask() only notes the request and the CET poll
  // (uninstall.lua) opens it a little later (TickPending). Confirmed in test14: the picker's popup now stays open.
  private let m_pendingAsk: Bool;
  private let m_askShownAt: Float;
  // 1.7.9-test15 (Gary, test14: no result popup after a confirmed run; Mod Settings asked twice): the game clock STOPS
  // while a menu is open (every uninstall.txt line of a run had one timestamp), so test13/14's timings and the "Confirm
  // within 0.3 s" guard measured nothing - the guard threw away a real Confirm in Mod Settings and asked again. All
  // timing now uses CET's real clock (os.clock, handed in by uninstall.lua's poll), and the guard is gone.
  // Result / "Working" popups go through a queue the poll opens, never in the same moment another popup closes (a
  // popup opened while the Confirm popup was still closing never showed).
  private let m_clock: Float;
  private let m_nextPopupAt: Float;
  private let m_queue: array<String>;
  private let m_queueWork: array<Bool>;
  // 1.7.9-test16 - ROOT CAUSE of "no result popup" (test13-15; the Confirm and "Working" popups did show): the result
  // popup's token was thrown away (GenericMessageNotification.Show(...) without keeping what it returns). The popup's
  // own data holds the token only WEAKLY (inkGameNotificationData.token is a weak handle - WolvenKit RED4 type dump),
  // so nothing kept it alive: it was released at the end of the call, before the game had loaded the popup's widget
  // (popups load asynchronously), and the popup never appeared. Every Show in the game's own scripts keeps the token
  // in a member field (13 of 13 in the 2.31 decompilation); our Confirm (m_askToken) and Working (m_workToken) popups
  // did too, which is why only those showed. Fix: the result popup keeps its token (m_resultToken) with a close
  // listener, like the others. Also: every step is logged, the file is no longer emptied by the next ask in the same
  // session (test15's evidence of the confirmed runs was wiped by the cancel that followed), and the poll checks that
  // a popup it opened is really on screen (retried once, then the HUD line + the file).
  private let m_resultToken: ref<inkGameNotificationToken>;
  private let m_resultText: String;
  private let m_resultShownAt: Float;
  private let m_resultTries: Int32;
  private let m_resultSeen: Bool;
  private let m_askSeen: Bool;
  private let m_askChecked: Bool;
  private let m_searchWorks: Bool;      // the on-screen search found our Confirm popup once this session
  private let m_fileStarted: Bool;      // uninstall.txt is emptied once per game session, then appended to

  public static func Get() -> ref<SCPUninstallService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPUninstallService") as SCPUninstallService;
  }

  public func IsBusy() -> Bool {
    return this.m_requested || this.m_running;
  }

  // Only in a loaded game: not in the main menu, not while a save is loading (no player / no equipment data yet).
  public static func InGame() -> Bool {
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !IsDefined(EquipmentSystem.GetData(player)) {
      return false;
    }
    return !GameInstance.GetSystemRequestsHandler().IsPreGame();
  }

  // The one way in for the picker button and the Mod Settings switch. Called from inside a button press, so it only
  // notes the request; the CET tick opens the popup (TickPending). controller = the menu that asked (null: the Mod
  // Settings screen if open, else the HUD line).
  // Auto-detection only calls this with a loaded inventory/Mod Settings menu.
  public func AskLegacyMigration() -> Bool {
    let where = this.Where();
    if !SCPUninstallService.InGame() || !SCPBridgeStateService.CetRunning()
      || !IsDefined(where) || this.IsBusy() || this.m_pendingAsk
      || IsDefined(this.m_askToken) || IsDefined(this.m_resultToken) || IsDefined(this.m_workToken) {
      return false;
    };
    this.Ask(where);
    return true;
  }

  public func Ask(controller: wref<worlduiIGameController>) -> Void {
    if IsDefined(controller) {
      this.m_controller = controller;
    }
    if !SCPBridgeStateService.CetRunning() {
      // no CET tick to open a popup with - and nothing could run without it anyway
      this.LogFresh("asked, not possible: Cyber Engine Tweaks is not running");
      this.Hud(SCPLocalization.Text("popup.uninstall_needs_cet"));
      return;
    }
    if this.m_pendingAsk || IsDefined(this.m_askToken) {
      this.Log("asked again while the Confirm popup is already open / on its way - ignored (one popup per ask)");
      return;
    }
    this.LogFresh("asked - the popup opens on the next CET poll (never inside the press that asked)");
    this.m_pendingAsk = true;
  }

  // From uninstall.lua's poll (outside any press, also while a menu pauses the game; now = CET's real clock in s):
  // open the popup Ask() noted, else the next queued message. One popup at a time; every step is logged.
  public func TickPending(now: Float) -> Void {
    let text: String;
    let stage: Int32 = 0;
    let where: wref<worlduiIGameController>;
    let work: Bool;
    this.m_clock = now;
    // 1.7.9-test16: once per Confirm popup, ~0.5 s after it opened - is it really on screen? (This also tells whether
    // the on-screen search can see popups at all, before it is trusted for the result popup.)
    if IsDefined(this.m_askToken) && !this.m_askChecked && now - this.m_askShownAt >= 0.5 {
      this.m_askChecked = true;
      this.m_askSeen = SCPUninstallService.PopupOnScreen();
      if this.m_askSeen {
        this.m_searchWorks = true;
      }
      this.Log(this.m_askSeen ? "Confirm popup is on screen"
        : "Confirm popup not found by the on-screen search (a note only - the search is then not used for the result)");
    }
    if IsDefined(this.m_askToken) && !IsDefined(this.Where()) {
      // the menu was closed with the Confirm popup still open and no close callback came: that is a Cancel
      this.m_askToken = null;
      this.m_askStage = 0;
      this.Log("the menu closed while the Confirm popup was open - treated as Cancel, nothing changed");
      this.ResetSwitch();
    }
    if IsDefined(this.m_resultToken) {
      this.CheckResultShown(now);
      return;       // the result popup is open (or being checked): nothing else opens on top of it
    }
    if IsDefined(this.m_askToken) || now < this.m_nextPopupAt {
      return;       // a Confirm popup is open, or one has just closed
    }
    if !this.m_pendingAsk {
      if ArraySize(this.m_queue) == 0 {
        return;
      }
      text = this.m_queue[0];
      work = this.m_queueWork[0];
      ArrayErase(this.m_queue, 0);
      ArrayErase(this.m_queueWork, 0);
      this.Log("poll: opening the queued " + (work ? "Working" : "result") + " popup (" + IntToString(ArraySize(this.m_queue))
        + " more waiting)");
      where = this.Where();
      if !IsDefined(where) {
        this.NoMenu(text, work);
        return;
      }
      if work {
        this.m_workToken = GenericMessageNotification.Show(where, "Legacy item migration", text,
          GenericMessageNotificationType.OK);
        this.Log(IsDefined(this.m_workToken) ? "Working popup open requested on " + NameToString(where.GetClassName())
          : "Working popup: the game gave no token");
      } else {
        this.m_resultTries = 0;
        this.OpenResult(where, text, now);
      }
      this.m_nextPopupAt = now + 0.5;
      return;
    }
    this.m_pendingAsk = false;
    if !SCPUninstallService.InGame() {
      text = SCPLocalization.Text("popup.uninstall_nogame");
    } else {
      if this.IsBusy() {
        text = SCPLocalization.Text("popup.uninstall_busy");
      } else {
        text = "Legacy skin-changed items were detected, or migration was requested. Convert them to vanilla inventory records and keep supported skins as runtime preferences? Extra-slot mods go to your backpack. Legacy bonus stats may be lost. Only the reachable stash is included. Back up your save before confirming. Cancel to leave items unchanged.";
        stage = 1;
      }
    }
    where = this.Where();
    if !IsDefined(where) {
      // no menu to show a popup on (the inventory / Mod Settings was closed meanwhile): say it on the HUD instead
      this.Log("no menu open to show the popup on - HUD line instead");
      this.Hud(stage == 1 ? "Open the inventory or Mod Settings to confirm legacy migration." : text);
      return;
    }
    this.m_askStage = stage;
    this.m_askShownAt = now;
    this.m_askChecked = false;
    this.m_askToken = GenericMessageNotification.Show(where, "Legacy item migration", text,
      stage == 1 ? GenericMessageNotificationType.ConfirmCancel : GenericMessageNotificationType.OK);
    if IsDefined(this.m_askToken) {
      this.m_askToken.RegisterListener(this, n"OnAskClosed");
      this.Log((stage == 1 ? "Confirm popup opened" : "message popup opened: " + text) + " (on "
        + NameToString(where.GetClassName()) + ")");
    } else {
      this.Log("the popup could not be opened - HUD line instead");
      this.Hud(stage == 1 ? "Open the inventory or Mod Settings to confirm legacy migration." : text);
    }
  }

  // 1.7.9-test16: the result popup KEEPS its token (see m_resultToken above) and listens for its close.
  private func OpenResult(where: wref<worlduiIGameController>, text: String, now: Float) -> Void {
    this.m_resultText = text;
    this.m_resultShownAt = now;
    this.m_resultSeen = false;
    this.m_resultTries += 1;
    this.m_resultToken = GenericMessageNotification.Show(where, "Legacy item migration", text,
      GenericMessageNotificationType.OK);
    if IsDefined(this.m_resultToken) {
      this.m_resultToken.RegisterListener(this, n"OnResultClosed");
      this.Log("result popup open requested on " + NameToString(where.GetClassName()) + " (try "
        + IntToString(this.m_resultTries) + "), token kept");
    } else {
      this.Log("result popup: the game gave no token");
      this.NoMenu(text, false);
    }
  }

  // About 1 s after the result popup was asked for: is it on screen? Not there although the same search saw the
  // Confirm popup -> opened once more; still not -> the HUD line + this file. The search is trusted only after it has
  // seen our Confirm popup this session, so a popup it cannot see is never opened twice.
  private func CheckResultShown(now: Float) -> Void {
    let where: wref<worlduiIGameController>;
    if !IsDefined(this.Where()) {
      this.m_resultToken = null;
      this.Log("the menu closed with the result popup open - done with it");
      return;
    }
    if this.m_resultSeen || now - this.m_resultShownAt < 1.0 {
      return;
    }
    if SCPUninstallService.PopupOnScreen() {
      this.m_resultSeen = true;
      this.Log("result popup opened - it is on screen");
      return;
    }
    if !this.m_searchWorks {
      this.m_resultSeen = true;
      this.Log("result popup opened (the on-screen search cannot see popups on this menu - not checked)");
      return;
    }
    this.m_resultToken = null;
    if this.m_resultTries < 2 {
      where = this.Where();
      if IsDefined(where) {
        this.Log("result popup NOT on screen after 1 s - opening it again");
        this.OpenResult(where, this.m_resultText, now);
        return;
      }
    }
    this.Log("result popup did not appear");
    this.NoMenu(this.m_resultText, false);
  }

  protected cb func OnResultClosed(data: ref<inkGameNotificationData>) -> Bool {
    this.Log("result popup closed by the player after about " + FloatToStringPrec(this.m_clock - this.m_resultShownAt, 2) + " s");
    this.m_resultToken = null;
    this.m_resultSeen = false;
    this.m_nextPopupAt = this.m_clock + 0.75;
    return true;
  }

  // No popup possible: the HUD warning line, and the text in uninstall.txt so it is never lost.
  private func NoMenu(text: String, work: Bool) -> Void {
    if work {
      this.Log("no menu open for the Working popup - skipped (the result follows)");
      return;
    }
    this.Log("no popup possible (no menu open / not shown) - HUD line instead. Result: " + SCPUninstallService.OneLine(text));
    this.Hud(text);
  }

  // Our popups are GenericMessageNotification controllers; true when one is in any ink layer right now.
  private static func PopupOnScreen() -> Bool {
    for layer in GameInstance.GetInkSystem().GetLayers() {
      for c in layer.GetGameControllers() {
        if IsDefined(c) && Equals(c.GetClassName(), n"GenericMessageNotification") {
          return true;
        }
      }
    }
    return false;
  }

  private static func OneLine(text: String) -> String {
    let copy: String = text;     // StrReplace rewrites the string it is handed (SkinScopeFitting.reds note)
    copy = StrReplace(copy, "\n\n", " / ");
    return StrReplace(copy, "\n", " / ");
  }

  private func ResetSwitch() -> Void {
    let settings: ref<SCPUninstallSettings> = GameInstance.GetScriptableSystemsContainer(GetGameInstance())
      .Get(n"SCPUninstallSettings") as SCPUninstallSettings;
    if IsDefined(settings) {
      settings.ResetFromPopup();
    }
  }


  // ONLY an explicit Confirm starts a run. Anything else (Cancel, Esc, a close without close data) is a cancel.
  protected cb func OnAskClosed(data: ref<inkGameNotificationData>) -> Bool {
    let stage: Int32 = this.m_askStage;
    let result = data as GenericMessageNotificationCloseData;
    let settings: ref<SCPUninstallSettings> = GameInstance.GetScriptableSystemsContainer(GetGameInstance())
      .Get(n"SCPUninstallSettings") as SCPUninstallSettings;
    let open: Float = this.m_clock - this.m_askShownAt;     // real seconds, to the last CET poll (0.25 s steps)
    let value: String = IsDefined(result) ? IntToString(EnumInt(result.result)) : "no close data";
    let confirmed: Bool = stage == 1 && IsDefined(result) && Equals(result.result, GenericMessageNotificationResult.Confirm);
    this.m_askToken = null;
    this.m_askStage = 0;
    this.m_nextPopupAt = this.m_clock + 0.75;     // the next popup waits until this one has finished closing
    this.Log("popup closed after about " + FloatToStringPrec(open, 2) + " s, result " + value
      + " (0 Cancel, 1 Confirm, 2 OK)" + (confirmed ? " = Confirm" : ""));
    if IsDefined(settings) {
      settings.ResetFromPopup();       // the Mod Settings switch goes off again (outside its Apply - the safe place)
    }
    if !confirmed {
      if stage == 1 {
        this.Log("cancelled - nothing changed");
      }
      return true;
    }
    if !SCPUninstallService.InGame() {
      this.ShowText(SCPLocalization.Text("popup.uninstall_nogame"));
      return true;
    }
    if !this.Request() {
      this.ShowText(SCPLocalization.Text("popup.uninstall_busy"));
      return true;
    }
    this.Log("confirmed by the player - the CET half starts on its next poll");
    return true;
  }

  // CET console: GetMod("SkinChangerPlus").prepare_uninstall() - typing it is the confirmation (no popup).
  public func StartFromConsole() -> String {
    if !SCPUninstallService.InGame() {
      return SCPLocalization.Text("popup.uninstall_nogame");
    }
    if this.AskLegacyMigration() {
      return "Legacy migration confirmation requested.";
    };
    return "Open the inventory or Mod Settings to confirm legacy migration.";
  }

  // From the Confirm popup / the console. Lua picks it up on its next poll (uninstall.lua, every 0.25 s).
  public func Request() -> Bool {
    if this.m_requested || this.m_running {
      return false;
    }
    this.m_requested = true;
    return true;
  }

  // ---- called from Lua (uninstall.lua) ----

  public func TakeRequest() -> Bool {
    if !this.m_requested {
      return false;
    }
    this.m_requested = false;
    this.m_running = true;
    return true;
  }

  // The one mapping the picker, RESTORE DEFAULT and the swap guard use, so Lua does not keep its own copy.
  public func VanillaIdFor(recordId: String) -> String {
    return SCPInventoryVariants.VanillaIdFor(recordId);
  }

  // V's stash (the apartment stash all apartments share since 2.0). Only there while it is streamed in, i.e. when V
  // is at home near it; null otherwise, and the result then says the stash was not checked.
  public func GetStash() -> ref<GameObject> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(16570246047455160070ul)) as GameObject;
  }

  // 1.7.9-test12: right after the scan - what is about to happen, until the result replaces it.
  public func Started(items: Int32, stashState: Int32) -> Void {
    let text: String = SCPLocalization.Text1(stashState == 1 ? "popup.uninstall_working_stash" : "popup.uninstall_working_nostash",
      "n", IntToString(items));
    this.Log("started: " + IntToString(items) + " item(s) to change, stash " + (stashState == 1 ? "found" : "not reachable from here"));
    if items == 0 {
      return;      // 1.7.9-test13: nothing to work on - the result follows straight away, no "Working" popup before it
    }
    this.Queue(text, true);
    this.Log("Working popup queued");
  }

  private func Queue(text: String, work: Bool) -> Void {
    ArrayPush(this.m_queue, text);
    ArrayPush(this.m_queueWork, work);
  }

  // stashState: 1 = the stash was checked, 0 = it could not be reached from here.
  // leftOver (test12): what a fresh scan of the backpack (+ stash) still finds on this mod's records afterwards.
  public func Finish(guns: Int32, scopes: Int32, mods: Int32, failed: Int32, stashState: Int32, leftOver: Int32) -> Void {
    let text: String;
    this.m_running = false;
    text = "Legacy migration: " + IntToString(guns) + " weapon(s), " + IntToString(scopes)
      + " scope(s), " + IntToString(mods) + " mod(s) returned to backpack.";
    if failed > 0 { text += "\nFailed operations: " + IntToString(failed); };
    if leftOver > 0 {
      text += "\nLegacy items remaining: " + IntToString(leftOver) + ". Retry after checking the migration log.";
    } else {
      if leftOver < 0 { text += "\nVerification scan failed. Migration not marked complete."; }
      else { text += "\nChecked inventory contains no remaining legacy items."; };
    };
    if stashState == 0 { text += "\nStash not checked; open inventory near your stash to migrate it later."; };
    this.Log("done: " + IntToString(guns) + " weapon(s), " + IntToString(scopes) + " scope(s), " + IntToString(mods)
      + " mod(s), " + IntToString(failed) + " failed; still on this mod's records afterwards: " + IntToString(leftOver)
      + "; stash " + (stashState == 1 ? "checked" : "NOT checked"));
    this.ShowText(text);
  }

  // Lua gave up (the save was left or the player went away mid-way). Nothing half-done: each gun is one swap.
  public func Abort(guns: Int32) -> Void {
    this.m_running = false;
    this.Log("stopped after " + IntToString(guns) + " weapon(s)");
    this.ShowText(SCPLocalization.Text1("popup.uninstall_stopped", "n", IntToString(guns)));
  }

  // The result: on the menu that asked when it is still open (Mod Settings / the inventory), else the HUD warning
  // line so it is not lost. The "Working on..." popup is closed first.
  public func ShowText(text: String) -> Void {
    let i: Int32 = ArraySize(this.m_queue) - 1;
    while i >= 0 {
      if this.m_queueWork[i] {          // a "Working" popup not shown yet is not needed any more
        ArrayErase(this.m_queue, i);
        ArrayErase(this.m_queueWork, i);
      }
      i -= 1;
    }
    if IsDefined(this.m_workToken) {
      this.m_workToken.TriggerCallback(null);
      this.m_workToken = null;
      this.m_nextPopupAt = this.m_clock + 0.75;
      this.Log("Working popup closed for the result");
    }
    this.Queue(text, false);           // opened by the next poll (uninstall.lua keeps polling after a run)
    this.Log("result queued (" + IntToString(ArraySize(this.m_queue)) + " waiting): " + SCPUninstallService.OneLine(text));
  }

  private func Where() -> wref<worlduiIGameController> {
    let screen = SCPUninstallService.FindSettingsScreen();
    if IsDefined(screen) {
      return screen;
    }
    if IsDefined(this.m_controller) && SCPUninstallService.StillShown(this.m_controller) {
      return this.m_controller;
    }
    for layer in GameInstance.GetInkSystem().GetLayers() {
      for c in layer.GetGameControllers() {
        if IsDefined(c) && (Equals(c.GetClassName(), n"gameuiInventoryGameController")
          || Equals(c.GetClassName(), n"InventoryMenuGameController")
          || Equals(c.GetClassName(), n"BackpackMainGameController")
          || Equals(c.GetClassName(), n"inventoryMenuGameController")
          || Equals(c.GetClassName(), n"backpackMainGameController")) {
          return c as worlduiIGameController;
        };
      }
    }
    return null;
  }

  // A menu that was closed meanwhile is no longer in any ink layer.
  private static func StillShown(controller: wref<worlduiIGameController>) -> Bool {
    for layer in GameInstance.GetInkSystem().GetLayers() {
      for c in layer.GetGameControllers() {
        if IsDefined(c) && (c as worlduiIGameController) == controller {
          return true;
        }
      }
    }
    return false;
  }

  public func Hud(text: String) -> Void {
    let msg: SimpleScreenMessage;
    msg.isShown = true;
    msg.duration = 12.0;
    msg.message = text;
    GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().UI_Notifications)
      .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(msg), true);
  }

  // r6\storages\shared\SkinChangerPlus.uninstall.txt - one line per step / item (Lua writes the item lines through
  // here too). Started() begins a fresh file each run.
  public func Log(text: String) -> Void {
    this.Write(text, false);
  }

  public func LogFresh(text: String) -> Void {
    this.Write(text, true);
  }

  // 1.7.9-test16: the file is emptied only by the FIRST ask / console start of a game session; later asks append a
  // separator, so a cancel no longer wipes the lines of the confirmed runs before it.
  private func Write(text: String, fresh: Bool) -> Void {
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
    file = storage.GetFile("SkinChangerPlus.uninstall.txt");
    if !IsDefined(file) {
      return;
    }
    // CET's real clock (seconds since CET started) at the last poll - the game clock stops in menus
    let truncate: Bool = fresh && !this.m_fileStarted;
    if fresh && this.m_fileStarted {
      file.WriteText("---- next ask ----\n", SCPStorageWriteMode.Append);
    }
    this.m_fileStarted = true;
    file.WriteText(FloatToStringPrec(this.m_clock, 2) + " " + text + "\n",
      truncate ? SCPStorageWriteMode.Truncate : SCPStorageWriteMode.Append);
  }

  // The Mod Settings screen controller (looked up by class name, as in Glamdoc Skin Unlocker / More Weapon Loadouts).
  public static func FindSettingsScreen() -> wref<worlduiIGameController> {
    for layer in GameInstance.GetInkSystem().GetLayers() {
      for c in layer.GetGameControllers() {
        if IsDefined(c) && Equals(c.GetClassName(), n"ModStngsMainGameController") {
          return c as worlduiIGameController;
        }
      }
    }
    return null;
  }
}

// The Mod Settings page. The labels stay English: Mod Settings reads them straight from these attributes, and this mod
// does not require ArchiveXL (which is what translates other mods' Mod Settings labels). The popups are translated.
public class SCPUninstallSettings extends ScriptableSystem {
  @runtimeProperty("ModSettings.mod", "Weapon and Scope Skin Changer Plus")
  @runtimeProperty("ModSettings.category", "Legacy migration")
  @runtimeProperty("ModSettings.category.order", "1")
  @runtimeProperty("ModSettings.displayName", "Migrate legacy items")
  @runtimeProperty("ModSettings.description", "Turn on, press APPLY, then confirm. Migrates old custom item records to vanilla items and supported runtime skins. Extra-slot mods return to backpack; legacy bonus stats may be lost. Back up your save first. The reachable stash is included.")
  public let scpPrepareUninstall: Bool = false;

  private let m_busy: Bool;     // re-entry guard (inside the Apply callback / resetting the switch)

  @if(ModuleExists("ModSettingsModule"))
  private func OnAttach() -> Void {
    ModSettings.RegisterListenerToClass(this);
    ModSettings.RegisterListenerToModifications(this);
  }

  @if(ModuleExists("ModSettingsModule"))
  private func OnDetach() -> Void {
    ModSettings.UnregisterListenerToClass(this);
    ModSettings.UnregisterListenerToModifications(this);
  }

  // Never switches the switch back from in here (that froze the game in Glamdoc test2); only asks for the popup.
  // 1.7.9-test12: the old "IsDefined(this.m_token)" guard is gone - a popup closed without its callback left it set,
  // and the switch then did nothing for the rest of the session (one of jriftee's silent exits).
  @if(ModuleExists("ModSettingsModule"))
  public cb func OnModVariableChangeAccepted(groupPath: CName, varName: CName) -> Void {
    if !Equals(varName, n"scpPrepareUninstall") || this.m_busy {
      return;
    }
    let v = SCPUninstallSettings.FindVar(varName) as ModConfigVarBool;
    if !IsDefined(v) || !v.GetValue() {
      return;
    }
    this.m_busy = true;
    let service = SCPUninstallService.Get();
    if IsDefined(service) {
      service.Ask(SCPUninstallService.FindSettingsScreen());   // no screen found: the service says so on the HUD
    }
    this.m_busy = false;
  }

  // The service's popup closed: switch the switch off again (never from inside Mod Settings' Apply).
  public func ResetFromPopup() -> Void {
    if this.m_busy {
      return;
    }
    this.m_busy = true;
    this.ResetSwitch();
    this.m_busy = false;
  }

  @if(ModuleExists("ModSettingsModule"))
  public static func FindVar(name: CName) -> ref<ConfigVar> {
    for category in ModSettings.GetCategories(n"Weapon and Scope Skin Changer Plus") {
      for v in ModSettings.GetVars(n"Weapon and Scope Skin Changer Plus", category) {
        if Equals(v.GetName(), name) {
          return v;
        }
      }
    }
    return null;
  }

  @if(ModuleExists("ModSettingsModule"))
  private final func ResetSwitch() -> Void {
    this.scpPrepareUninstall = false;
    let v = SCPUninstallSettings.FindVar(n"scpPrepareUninstall") as ModConfigVarBool;
    if IsDefined(v) && v.GetValue() {
      v.SetValue(false);
      ModSettings.AcceptChanges();
    }
  }

  @if(!ModuleExists("ModSettingsModule"))
  private final func ResetSwitch() -> Void {
    this.scpPrepareUninstall = false;
  }
}
