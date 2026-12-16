// 1.7.8-cwc-test1 (17 Nov 2026): the PUBLIC "gun swapped" signal - SCP's side. The public types live in
// api/PublicApi.reds (module SkinChangerPlus.Api, docs\PUBLIC-API.md); this system is the one the Lua half calls
// (swap_signal.lua) at the moment a swap can no longer be rolled back. It turns the call into an event, writes one line
// to r6\storages\shared\SkinChangerPlus.api.txt, and hands the event to every registered listener.
// First user in mind: Custom Weapon Colours (keeps colours per ItemID - an SCP swap made a new ItemID and the colour was
// lost). The author agreed to compatibility work (Nexus PM, 16-17 Nov).

import SkinChangerPlus.Api.*
import RedFileSystem.*

public class SCPSwapSignal extends ScriptableSystem {
  // What the picker asked for just before it sent a gun swap (look / krausser / restore). Lua only knows "swap".
  private let m_nextReason: CName;
  private let m_nextReasonTime: Float;

  public static func Get(game: GameInstance) -> ref<SCPSwapSignal> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"SCPSwapSignal") as SCPSwapSignal;
  }

  private static func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
  }

  // The picker, right before SCPCommandBridge.QueueSwap*: the reason the NEXT gun swap reports. Kept 15 s at most, so a
  // command that never ran cannot label a later, unrelated swap.
  public static func NoteNextReason(reason: CName) -> Void {
    let self: ref<SCPSwapSignal> = SCPSwapSignal.Get(GetGameInstance());
    if IsDefined(self) {
      self.m_nextReason = reason;
      self.m_nextReasonTime = SCPSwapSignal.Now();
    }
  }

  private func TakeReason(fromLua: String) -> CName {
    let reason: CName = StringToName(fromLua);
    if StrLen(fromLua) == 0 {
      reason = n"swap";
    }
    if Equals(reason, n"swap") && NotEquals(this.m_nextReason, n"") && SCPSwapSignal.Now() - this.m_nextReasonTime < 15.0 {
      reason = this.m_nextReason;
    }
    this.m_nextReason = n"";
    return reason;
  }

  // 1.7.9-test9: the reason the NEXT gun swap will report, without using it up (Lua asks just before WeaponReplaced, so
  // cwc_paint.lua can tell "the player picked one of our looks" from a Krausser toggle).
  public func EffectiveReason(fromLua: String) -> String {
    let reason: CName = StringToName(fromLua);
    if StrLen(fromLua) == 0 {
      reason = n"swap";
    }
    if Equals(reason, n"swap") && NotEquals(this.m_nextReason, n"") && SCPSwapSignal.Now() - this.m_nextReasonTime < 15.0 {
      reason = this.m_nextReason;
    }
    return NameToString(reason);
  }

  private static func Key(id: ItemID) -> String {
    return ToString(ItemID.GetCombinedHash(id)) + " (" + TDBID.ToStringDEBUG(ItemID.GetTDBID(id)) + ")";
  }

  // ---- called from Lua (swap_signal.lua) ----

  public func WeaponReplaced(oldID: ItemID, newID: ItemID, reason: String) -> Void {
    let events: ref<SCPSwapEvents> = SCPSwapEvents.Get(this.GetGameInstance());
    let evt: ref<SCPWeaponReplacedEvent> = new SCPWeaponReplacedEvent();
    evt.oldItemID = oldID;
    evt.newItemID = newID;
    evt.oldRecord = ItemID.GetTDBID(oldID);
    evt.newRecord = ItemID.GetTDBID(newID);
    evt.reason = this.TakeReason(reason);
    SCPApiLog.Line("WeaponReplaced " + NameToString(evt.reason) + ": " + SCPSwapSignal.Key(oldID) + " -> " + SCPSwapSignal.Key(newID)
      + ", listeners " + ToString(IsDefined(events) ? events.ListenerCount() : -1));
    if IsDefined(events) {
      events.DispatchWeaponReplaced(evt);
    }
  }

  public func PartReplaced(weaponID: ItemID, oldID: ItemID, newID: ItemID, slot: String, reason: String) -> Void {
    let events: ref<SCPSwapEvents> = SCPSwapEvents.Get(this.GetGameInstance());
    let evt: ref<SCPPartReplacedEvent> = new SCPPartReplacedEvent();
    evt.weaponItemID = weaponID;
    evt.oldItemID = oldID;
    evt.newItemID = newID;
    evt.oldRecord = ItemID.GetTDBID(oldID);
    evt.newRecord = ItemID.GetTDBID(newID);
    evt.slot = TDBID.Create(slot);
    evt.reason = StrLen(reason) > 0 ? StringToName(reason) : n"swap";
    SCPApiLog.Line("PartReplaced " + NameToString(evt.reason) + " in " + slot + " on " + SCPSwapSignal.Key(weaponID) + ": "
      + SCPSwapSignal.Key(oldID) + " -> " + SCPSwapSignal.Key(newID) + ", listeners " + ToString(IsDefined(events) ? events.ListenerCount() : -1));
    if IsDefined(events) {
      events.DispatchPartReplaced(evt);
    }
  }

  public func LookChangedInPlace(itemID: ItemID, record: String, oldLook: String, newLook: String, reason: String) -> Void {
    let events: ref<SCPSwapEvents> = SCPSwapEvents.Get(this.GetGameInstance());
    let evt: ref<SCPLookChangedInPlaceEvent> = new SCPLookChangedInPlaceEvent();
    evt.itemID = itemID;
    evt.record = TDBID.Create(record);
    evt.oldLook = StringToName(oldLook);
    evt.newLook = StringToName(newLook);
    evt.reason = StrLen(reason) > 0 ? StringToName(reason) : n"record_look";
    SCPApiLog.Line("LookChangedInPlace " + NameToString(evt.reason) + ": " + record + " " + oldLook + " -> " + newLook
      + " (item " + SCPSwapSignal.Key(itemID) + "), listeners " + ToString(IsDefined(events) ? events.ListenerCount() : -1));
    if IsDefined(events) {
      events.DispatchLookChangedInPlace(evt);
    }
  }
}

// r6\storages\shared\SkinChangerPlus.api.txt - one line per signal (kept under 256 KB, older lines in .old.txt).
public abstract class SCPApiLog {
  public static func Line(text: String) -> Void {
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
    file = storage.GetFile("SkinChangerPlus.api.txt");
    if !IsDefined(file) {
      return;
    }
    if Equals(storage.Exists("SkinChangerPlus.api.txt"), FileSystemStatus.True) && file.GetSize() > Cast<Uint64>(262144) {
      old = storage.GetFile("SkinChangerPlus.api.old.txt");
      kept = false;
      if IsDefined(old) {
        kept = old.WriteText(file.ReadAsText(), FileSystemWriteMode.Truncate);
      }
      file.WriteText(kept ? "(older lines: SkinChangerPlus.api.old.txt)\n" : "(older lines dropped - over 256 KB)\n",
        FileSystemWriteMode.Truncate);
    }
    file.WriteText(FloatToStringPrec(EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance())), 3)
      + " " + text + "\n", FileSystemWriteMode.Append);
  }
}
