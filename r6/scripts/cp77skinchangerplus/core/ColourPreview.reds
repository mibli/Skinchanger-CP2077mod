// 1.7.10-test2 (23 Nov 2026) - MEASURE build for a 3D preview of Custom Weapon Colours presets (COLOURS tab).
// Plan and questions: docs\RESEARCH-1.7.10-preview-icons.md, section A (M1-M4).
//
// Two small pieces live here; everything that talks to CWC is Lua (colour_preview.lua, cwc_paint.lua), because CWC is
// only reachable by name at run time (no compile dependency on it):
//
//   SCPPaintProbe        while a colour preview / probe is open, catches every gun entity the game spawns for the
//                        previewed record (Codeware's Entity/AfterAttach callback - the same hook CWC's own editor
//                        uses to find its preview gun). Lua reads them (Count / At) and, when asked to, calls CWC's
//                        public paint call on them. Every catch is one line in SkinChangerPlus.extras.txt.
//   SCPPreviewLeftovers  the temporary preview guns SCP has made and not yet deleted, kept IN THE SAVE (persistent).
//                        A preview deletes its gun when it closes; if that never happened (CET reloaded mid-preview,
//                        a crash after a save...), the gun is still listed here and Lua deletes it, and clears any CWC
//                        paint rows it had, the next time a save is played (colour_preview.lua sweep). The scope
//                        preview's temporary gun + scope are listed too (the same gap existed there).

public class SCPPreviewLeftovers extends ScriptableSystem {
  private persistent let m_items: array<ItemID>;

  public static func Get() -> ref<SCPPreviewLeftovers> {
    return GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"SCPPreviewLeftovers") as SCPPreviewLeftovers;
  }

  public func Add(item: ItemID) -> Void {
    if ItemID.IsValid(item) && !ArrayContains(this.m_items, item) {
      ArrayPush(this.m_items, item);
    }
  }

  public func Remove(item: ItemID) -> Void {
    ArrayRemove(this.m_items, item);
  }

  public func Count() -> Int32 {
    return ArraySize(this.m_items);
  }

  public func At(i: Int32) -> ItemID {
    if i >= 0 && i < ArraySize(this.m_items) {
      return this.m_items[i];
    }
    return ItemID.None();
  }
}

public class SCPPaintProbe extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_record: TweakDBID;
  private let m_label: String;
  private let m_armedAt: Float;
  private let m_seen: array<wref<WeaponObject>>;

  public static func Get() -> ref<SCPPaintProbe> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPPaintProbe") as SCPPaintProbe;
  }

  private static func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
  }

  // Start catching gun entities of this item's record. Returns false when the callback could not be registered.
  public func Arm(gun: ItemID, label: String) -> Bool {
    let ok: Bool;
    this.Disarm();
    ArrayClear(this.m_seen);
    this.m_record = ItemID.GetTDBID(gun);
    this.m_label = label;
    this.m_armedAt = SCPPaintProbe.Now();
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/AfterAttach", this, n"OnEntityAttached")
      .AddTarget(EntityTarget.Type(n"WeaponObject"));
    ok = IsDefined(this.m_handler) && this.m_handler.IsRegistered();
    SCPExtras.Log("[colour preview] probe armed for " + TDBID.ToStringDEBUG(this.m_record) + " (" + label + "): "
      + (ok ? "entity hook registered" : "entity hook NOT registered (Codeware callback failed)"));
    return ok;
  }

  public func Disarm() -> Void {
    if IsDefined(this.m_handler) {
      this.m_handler.Unregister();
      this.m_handler = null;
    }
  }

  public func IsArmed() -> Bool {
    return IsDefined(this.m_handler);
  }

  protected cb func OnEntityAttached(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon: ref<WeaponObject> = evt.GetEntity() as WeaponObject;
    let id: ItemID;
    let owner: ref<GameObject>;
    let ownerText: String = "none";
    if !IsDefined(weapon) {
      return;
    }
    id = weapon.GetItemID();
    if ItemID.GetTDBID(id) != this.m_record || ArraySize(this.m_seen) >= 8 {
      return;
    }
    ArrayPush(this.m_seen, weapon);
    owner = weapon.GetOwner();
    if IsDefined(owner) {
      ownerText = NameToString(owner.GetClassName()) + (owner.IsPlayer() ? " (the player)" : "");
    }
    SCPExtras.Log("[colour preview] entity " + ToString(ArraySize(this.m_seen)) + " attached +"
      + FloatToStringPrec(SCPPaintProbe.Now() - this.m_armedAt, 2) + " s after arming (" + this.m_label + "): seed "
      + ToString(ItemID.GetRngSeed(id)) + ", counter " + ToString(id.uniqueCounter) + ", hash " + ToString(ItemID.GetCombinedHash(id))
      + ", preview flag " + ToString(ItemID.HasFlag(id, gameEItemIDFlag.Preview)) + ", owner " + ownerText);
  }

  public func Count() -> Int32 {
    return ArraySize(this.m_seen);
  }

  // The caught entity, or null once it is gone.
  public func At(i: Int32) -> ref<WeaponObject> {
    if i >= 0 && i < ArraySize(this.m_seen) {
      return this.m_seen[i];
    }
    return null;
  }
}

// ---- showing it: the same two 3D views SCP already uses ------------------------------------------------------------
// inspect = the game's item inspection (item_preview.inkwidget, as PREVIEW of a look); otherwise the wardrobe
// previewer V holds the gun in (as the scope picker's PREVIEW). reopen = come back to the picker when it closes
// (false for the console probes, which are started from the backpack, not from the picker).

@addField(InventoryItemModeLogicController)
private let scpNoReopen: Bool;

@addMethod(InventoryItemModeLogicController)
public final func SCPShowColourPreview(gun: ItemID, label: String, inspect: Bool, reopen: Bool) -> Bool {
  let bridge = SCPBridgeStateService.Get();
  let shown: Bool;
  if !ItemID.IsValid(gun) {
    return false;
  }
  this.scpNoReopen = !reopen;
  if inspect {
    shown = this.SCPShowPreviewItem(gun, label);
    if shown && IsDefined(bridge) {
      bridge.SetScopePreviewOpen(true);     // Lua waits for this to go false (OnSCPPreviewClosed) to clean up
    }
  } else {
    shown = this.SCPShowScopePreviewItem(gun, label);
  }
  if !shown {
    this.scpNoReopen = false;
  }
  SCPExtras.Log("[colour preview] " + (inspect ? "item inspection" : "wardrobe previewer") + " asked for " + label
    + ": " + (shown ? "shown" : "NOT shown"));
  return shown;
}

@addMethod(InventoryItemModeLogicController)
public final func SCPTakeNoReopen() -> Bool {
  let skip: Bool = this.scpNoReopen;
  this.scpNoReopen = false;
  return skip;
}
