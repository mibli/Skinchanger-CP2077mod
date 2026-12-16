// Skin Changer Plus - PUBLIC API, version 1 (1.7.8-cwc-test1, 17 Nov 2026). Guide for other modders: docs\PUBLIC-API.md.
//
// Skin Changer Plus (SCP) changes a gun's look by REPLACING the gun with a new item (a new ItemID on another record)
// that keeps its tier, mods, attachments, equip slot, favourite mark and name. Mods that keep data per ItemID (colours,
// stats, notes...) lose track of the gun unless they hear about the swap. This file is the signal for that:
//   - SCPWeaponReplacedEvent      a gun was replaced by a new item       (look change, Krausser bonus, RESTORE DEFAULT,
//                                                                         UNDO / REDO SKIN, Prepare to uninstall)
//   - SCPPartReplacedEvent        a part on a gun was replaced by a new item (scope look, attachment / mod tier buttons)
//   - SCPLookChangedInPlaceEvent  a gun kept its item AND record, only its look changed (quest guns: Johnny's Malorian)
//
// STABILITY PROMISE: class names, field names and method signatures in this module never change or go away. New
// fields / events / reasons may be ADDED (check SCPSwapEvents.Version()). Nothing here is saved with the game.
//
// Using it without a hard dependency: this file is the redscript module "SkinChangerPlus.Api", so a mod can wrap its
// listener in   @if(ModuleExists("SkinChangerPlus.Api"))   and still compile when SCP is not installed.

module SkinChangerPlus.Api

// A gun was replaced by a new item. Fired once per replacement, AFTER the old item is gone and the new one is in the
// inventory with everything moved across (equipping the new item into the old slot may still be finishing).
public class SCPWeaponReplacedEvent extends IScriptable {
  public let oldItemID: ItemID;       // the gun that is gone (it no longer exists in the inventory)
  public let newItemID: ItemID;       // the gun that took its place
  public let oldRecord: TweakDBID;    // = ItemID.GetTDBID(oldItemID)
  public let newRecord: TweakDBID;    // = ItemID.GetTDBID(newItemID)
  // Why: n"look" (picker APPLY), n"krausser" (ADD / REMOVE KRAUSSER BONUS), n"restore" (RESTORE DEFAULT),
  // n"undo" / n"redo" (UNDO SKIN / REDO SKIN), n"uninstall" (Prepare to uninstall), n"swap" (any other).
  public let reason: CName;
}

// A part fitted to a gun was replaced by a new item in the same slot. The gun itself keeps its ItemID.
public class SCPPartReplacedEvent extends IScriptable {
  public let weaponItemID: ItemID;    // the gun the part is fitted to (unchanged)
  public let oldItemID: ItemID;       // the part that is gone
  public let newItemID: ItemID;       // the part now fitted in its place
  public let oldRecord: TweakDBID;
  public let newRecord: TweakDBID;
  public let slot: TweakDBID;         // e.g. t"AttachmentSlots.Scope", t"AttachmentSlots.PowerModule"
  // Why: n"scope_look" (scope picker APPLY), n"attachment_tier" (SCOPE / MUZZLE TIER 5 and their RESTORE),
  // n"mod_tier" (MODS TO MAX and its RESTORE), n"uninstall" (Prepare to uninstall), n"swap" (any other).
  public let reason: CName;
}

// A gun kept its ItemID AND its record; only the look changed. SCP does this for quest guns that must keep their
// record (today: Johnny's Malorian Arms 3516, Items.Preset_Silverhand_3516 and its starting-build copy). The look is
// set on the RECORD, so every item of that record shows it. Data kept per ItemID stays valid; a mod that paints the
// gun may want to re-apply or reset its paint for the new look.
public class SCPLookChangedInPlaceEvent extends IScriptable {
  public let itemID: ItemID;          // the gun the player changed it on
  public let record: TweakDBID;       // the record whose look changed
  public let oldLook: CName;          // SCP's look key before: n"original" (the game's own look), n"gold", ...
  public let newLook: CName;          // SCP's look key now
  public let reason: CName;           // n"record_look"
}

// Subclass this and override what you need; register an instance with SCPSwapEvents.AddListener.
public abstract class SCPSwapListener extends IScriptable {
  public func OnWeaponReplaced(evt: ref<SCPWeaponReplacedEvent>) -> Void {}
  public func OnPartReplaced(evt: ref<SCPPartReplacedEvent>) -> Void {}
  public func OnLookChangedInPlace(evt: ref<SCPLookChangedInPlaceEvent>) -> Void {}
}

// The listener list. One per game session (a ScriptableSystem): register again after every load, e.g. from your own
// ScriptableSystem's OnAttach().
public class SCPSwapEvents extends ScriptableSystem {
  private let m_listeners: array<ref<SCPSwapListener>>;

  // 1 = this file. Bumped only when something is ADDED.
  public static func Version() -> Int32 {
    return 1;
  }

  public static func Get(game: GameInstance) -> ref<SCPSwapEvents> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(NameOf<SCPSwapEvents>()) as SCPSwapEvents;   // = n"SkinChangerPlus.Api.SCPSwapEvents"
  }

  public func AddListener(listener: ref<SCPSwapListener>) -> Void {
    if IsDefined(listener) && !ArrayContains(this.m_listeners, listener) {
      ArrayPush(this.m_listeners, listener);
    }
  }

  public func RemoveListener(listener: ref<SCPSwapListener>) -> Void {
    ArrayRemove(this.m_listeners, listener);
  }

  public func ListenerCount() -> Int32 {
    return ArraySize(this.m_listeners);
  }

  // ---- called by SCP itself (core/SwapSignal.reds); other mods only listen ----
  // Each listener gets the same event object: treat it as read-only. A listener added or removed during a dispatch
  // takes effect from the next event.

  public func DispatchWeaponReplaced(evt: ref<SCPWeaponReplacedEvent>) -> Void {
    let list: array<ref<SCPSwapListener>> = this.m_listeners;
    for listener in list {
      if IsDefined(listener) {
        listener.OnWeaponReplaced(evt);
      }
    }
  }

  public func DispatchPartReplaced(evt: ref<SCPPartReplacedEvent>) -> Void {
    let list: array<ref<SCPSwapListener>> = this.m_listeners;
    for listener in list {
      if IsDefined(listener) {
        listener.OnPartReplaced(evt);
      }
    }
  }

  public func DispatchLookChangedInPlace(evt: ref<SCPLookChangedInPlaceEvent>) -> Void {
    let list: array<ref<SCPSwapListener>> = this.m_listeners;
    for listener in list {
      if IsDefined(listener) {
        listener.OnLookChangedInPlace(evt);
      }
    }
  }
}
