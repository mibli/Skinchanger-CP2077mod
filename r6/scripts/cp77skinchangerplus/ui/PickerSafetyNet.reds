// 1.7.8-test1 PICKER SAFETY NET (TheAlmightyPebble 11 Nov, Bigdaddygas 5 Nov: Esc on the picker -> the inventory
// stays locked until a restart). The menus are blocked until Codeware's popup notification closes, which only
// happens at the end of the close chain: Close() -> HideCustomPopupEvent -> PopupsManager -> HidePopup -> Detach ->
// OnDetach -> OnHide (0.25 s fade-out) -> OnHideFinish -> OnHidden -> token callback. If any link is lost, nothing
// ever closes it. Gary never hit it, so this does not depend on knowing which link breaks:
//   - Close() starts a watch. About 1 s later (a DelaySystem timer that ignores time dilation, and as a second
//     trigger the CET Lua tick, which runs in menus), if OnHidden still has not run, the picker finishes the chain
//     itself (SCPInventoryPopup.ScpSafetyNet): HidePopup when OnDetach never ran, then stop the fade-out and run
//     OnHideFinish -> OnHidden, which closes the notification.
//   - Only the newest picker is watched (a generation number per picker), the finish runs at most once, and it
//     does nothing when the close already finished normally.
// Trace: r6\storages\shared\SkinChangerPlus.picker.txt (rolled to .picker.old.txt over 256 KB). A line with
// "!!!!! SAFETY NET FIRED" is the evidence that the normal chain broke, and says which step was missing.

import Codeware.UI.*
import RedFileSystem.*

public class SCPPickerGuard extends ScriptableService {
  private let m_gen: Int32;
  private let m_watched: ref<SCPInventoryPopup>;
  private let m_watchGen: Int32;
  private let m_watchSince: Float;
  private let m_testLock: Int32;      // test switch: 1 = lose the fade-out finish, 2 = lose the close request (one close)

  public static func Get() -> ref<SCPPickerGuard> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPPickerGuard") as SCPPickerGuard;
  }

  private static func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
  }

  // A picker is being built: its number.
  public static func NewPicker() -> Int32 {
    let pg = SCPPickerGuard.Get();
    if !IsDefined(pg) {
      return 0;
    }
    pg.m_gen += 1;
    return pg.m_gen;
  }

  // Close() ran: check on it in a second.
  public static func Watch(popup: ref<SCPInventoryPopup>) -> Void {
    let pg = SCPPickerGuard.Get();
    let callback: ref<SCPPickerSafetyNetCallback>;
    if !IsDefined(pg) || !IsDefined(popup) || popup.ScpHiddenDone() {
      return;
    }
    pg.m_watched = popup;
    pg.m_watchGen = popup.ScpGen();
    pg.m_watchSince = SCPPickerGuard.Now();
    callback = new SCPPickerSafetyNetCallback();
    callback.gen = popup.ScpGen();
    GameInstance.GetDelaySystem(GetGameInstance()).DelayCallback(callback, 1.0, false);
  }

  // OnHidden ran: nothing to watch.
  public static func Done(popup: ref<SCPInventoryPopup>) -> Void {
    let pg = SCPPickerGuard.Get();
    if IsDefined(pg) && IsDefined(pg.m_watched) && pg.m_watched == popup {
      pg.m_watched = null;
    }
  }

  // Called by the CET Lua tick (init.lua) a few times a second - the second trigger, in case the DelaySystem timer
  // does not run while the menu is open. Cheap when nothing is watched.
  public func Tick() -> Bool {
    if !IsDefined(this.m_watched) {
      return false;
    }
    if SCPPickerGuard.Now() - this.m_watchSince < 1.0 {
      return false;
    }
    this.Fire(this.m_watchGen, "CET tick");
    return true;
  }

  public func Fire(gen: Int32, via: String) -> Void {
    let popup: ref<SCPInventoryPopup>;
    if !IsDefined(this.m_watched) || gen != this.m_watchGen {
      return;     // finished normally, or a later close is the one being watched
    }
    popup = this.m_watched;
    this.m_watched = null;
    if popup.ScpHiddenDone() {
      return;
    }
    if gen != this.m_gen {
      SCPPickerLog.Line(gen, "safety net: a newer picker (#" + ToString(this.m_gen) + ") is open - this one left alone");
      return;
    }
    popup.ScpSafetyNet(via);
  }

  // CET console test switch (GetMod("SkinChangerPlus").test_picker_lock(n)): the next picker close loses one link
  // on purpose, so the safety net can be seen working. 0 = off.
  public func SetTestLock(mode: Int32) -> Void {
    this.m_testLock = mode;
    SCPPickerLog.Line(this.m_gen, "TEST switch set: test_picker_lock(" + ToString(mode) + ")");
  }

  public static func TakeTestLock(mode: Int32) -> Bool {
    let pg = SCPPickerGuard.Get();
    if !IsDefined(pg) || pg.m_testLock != mode {
      return false;
    }
    pg.m_testLock = 0;
    return true;
  }
}

public class SCPPickerSafetyNetCallback extends DelayCallback {
  public let gen: Int32;

  public func Call() -> Void {
    let pg = SCPPickerGuard.Get();
    if IsDefined(pg) {
      pg.Fire(this.gen, "1 s timer");
    }
  }
}

// r6\storages\shared\SkinChangerPlus.picker.txt - one line per step of every picker's life (diagnosis only; nothing
// reads it back). Over 256 KB it is copied to SkinChangerPlus.picker.old.txt and starts again.
public abstract class SCPPickerLog {
  public static func Secs(value: Float) -> String {
    return FloatToStringPrec(value, 2);
  }

  public static func Line(gen: Int32, text: String) -> Void {
    let service = SCPFileSystemService.Get();
    let storage: ref<FileSystemStorage>;
    let file: ref<File>;
    let old: ref<File>;
    let kept: Bool;
    if !IsDefined(service) {
      return;
    }
    storage = service.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.picker.txt");
    if !IsDefined(file) {
      return;
    }
    if Equals(storage.Exists("SkinChangerPlus.picker.txt"), FileSystemStatus.True) && file.GetSize() > Cast<Uint64>(262144) {
      old = storage.GetFile("SkinChangerPlus.picker.old.txt");
      kept = false;
      if IsDefined(old) {
        kept = old.WriteText(file.ReadAsText(), FileSystemWriteMode.Truncate);
      }
      file.WriteText(kept ? "(older lines: SkinChangerPlus.picker.old.txt)\n" : "(older lines dropped - over 256 KB)\n",
        FileSystemWriteMode.Truncate);
    }
    file.WriteText(FloatToStringPrec(EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance())), 3)
      + " picker #" + ToString(gen) + ": " + text + "\n", FileSystemWriteMode.Append);
  }
}
