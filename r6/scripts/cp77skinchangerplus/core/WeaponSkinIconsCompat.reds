// Compatibility with "Weapon Skin Icons" by its author (Nexus 35480, checked against 1.0.2) - 1.7.2.
// That mod stays OPTIONAL: everything that names it is compiled only when its module exists
// (@if(ModuleExists("WeaponSkinIcons"))), so without it this file does nothing and adds no requirement.
//
// What it does that clashes with us (read from its WeaponSkinIcons.reds):
//  1. ScriptableTweak WSIPinned walks EVERY gamedataWeaponItem_Record and, when a record's appearanceName +
//     appearanceResourceName match one of its looks, overwrites the record's iconPath with its own picture.
//     Our look records (Items.SCP*_<vanilla>__<look>) are exactly that shape, so a skinned gun's inventory tile
//     showed ITS render of the look, not ours - darker and differently lit than the picture the player just
//     chose in our picker (DuxBarbarorum, Nexus comment 178459320: "weird tint" in the inventory).
//     Fix: our yaml keeps a copy of each look record's icon in <record>.scpInvIcon (yaml is applied before any
//     ScriptableTweak, so the copy survives - tools/make-wsi-icon-backup.py), and RestoreOurIcons puts iconPath
//     back from it once the game session starts, after every ScriptableTweak has run.
//  2. When an item of a vanilla record it tracks enters the inventory and it has not read that item's look yet,
//     it queues a job (0.2 s later) that REPLACES the item with one of its own pinned records in a random look,
//     unless the item is already in a slot. Our swap engine gives exactly such items (an "Original" look, a
//     vanilla look picked by seed, the scope preview's temporary gun), so 0.2 s after a swap the gun could turn
//     into another look, and a preview gun could be left behind. Fix: the swap engine calls Protect(newItem)
//     straight after the gun appears; that gives the item a remembered look in Weapon Skin Icons' own table, so
//     its queued job finds nothing to do. When the gun is drawn, Weapon Skin Icons reads its real look as usual.
//
// Only reads/calls that mod's public functions; nothing of it is wrapped or replaced here.

@if(ModuleExists("WeaponSkinIcons"))
import WeaponSkinIcons.*

public abstract class SCPWsiCompat {

  // The look name we leave in Weapon Skin Icons' table for a gun we made. It is no look of theirs, so their
  // icon lookup finds nothing and the tile keeps the record's own icon - as without that mod.
  public static func HoldLook() -> CName {
    return n"SkinChangerPlus";
  }

  @if(ModuleExists("WeaponSkinIcons"))
  public static func Present() -> Bool {
    return true;
  }

  @if(!ModuleExists("WeaponSkinIcons"))
  public static func Present() -> Bool {
    return false;
  }

  @if(ModuleExists("WeaponSkinIcons"))
  public static func Protect(id: ItemID) -> Bool {
    let sys: ref<WSISystem>;
    if !ItemID.IsValid(id) {
      return false;
    }
    sys = WSISystem.Get(GetGameInstance());
    if !IsDefined(sys) || sys.RecordIndex(ItemID.GetTDBID(id)) < 0 {
      return false;                 // not a record that mod swaps
    }
    if NotEquals(sys.LookOf(id), n"") {
      return false;                 // it knows this item's look already
    }
    sys.Remember(id, SCPWsiCompat.HoldLook());
    return true;
  }

  @if(!ModuleExists("WeaponSkinIcons"))
  public static func Protect(id: ItemID) -> Bool {
    return false;
  }

  // Puts our inventory icon back on every weapon record that carries a scpInvIcon copy and lost it.
  // Returns how many records were changed; -1 when the other mod is not installed.
  @if(ModuleExists("WeaponSkinIcons"))
  public static func RestoreOurIcons() -> Int32 {
    let changed: Int32 = 0;
    let checked: Int32 = 0;
    let id: TweakDBID;
    let ours: String;
    for rec in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      if IsDefined(rec) {
        id = rec.GetID();
        ours = TweakDBInterface.GetString(id + t".scpInvIcon", "");
        if StrLen(ours) > 0 {
          checked += 1;
          if NotEquals(TweakDBInterface.GetString(id + t".iconPath", ""), ours) {
            TweakDBManager.SetFlat(id + t".iconPath", ToVariant(ours));
            TweakDBManager.UpdateRecord(id);
            changed += 1;
          }
        }
      }
    }
    ModLog(n"SkinChangerPlus", "Weapon Skin Icons found: " + ToString(checked) + " look records checked, "
      + ToString(changed) + " given our inventory icon back.");
    return changed;
  }

  @if(!ModuleExists("WeaponSkinIcons"))
  public static func RestoreOurIcons() -> Int32 {
    return -1;
  }
}

// Lua (swap_engine.lua) reaches Protect through this service, like SCPBridgeStateService.
public class SCPWsiCompatService extends ScriptableService {

  public func IsWeaponSkinIconsPresent() -> Bool {
    return SCPWsiCompat.Present();
  }

  public func Protect(id: ItemID) -> Bool {
    return SCPWsiCompat.Protect(id);
  }
}

// Runs once per game session, when every ScriptableTweak (theirs included) is long done.
public class SCPWsiCompatSystem extends ScriptableSystem {

  private func OnAttach() -> Void {
    if SCPWsiCompat.Present() {
      SCPWsiCompat.RestoreOurIcons();
    }
  }
}
