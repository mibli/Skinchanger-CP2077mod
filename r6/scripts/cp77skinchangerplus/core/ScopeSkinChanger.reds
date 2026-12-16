// Scope skins. The weapon side of this mod hands the player a different weapon RECORD with its
// appearanceName pinned; an attachment does not work that way at all. A scope's look is chosen by
// the item record's `visualTags`, and the tag is matched against the name of an appearance inside
// the scope's .app. So our scope records (r6/tweaks/skinchangerplus_scopes.yaml, generated) are the
// player's own scope record plus one tag - same stats, same quality, same everything but the look.
// (Not quite, until 1.5.1: six models have a separate Tier 5 record, and every look was built on the
// Tier 4 one - see SCPScopeCatalogue.ModelRecordFor / TierFiveRepairFor.)
//
// The catalogue of which model has which looks is generated into SkinScopeCatalogue.reds.

abstract class SCPScopeInspector {
  // The scope record EXACTLY as it is fitted, before it is mapped back to a vanilla model. Needed
  // for two things: telling the player their scope came from another mod and will be converted, and
  // the diagnosis file - "no button appeared" is otherwise impossible to tell apart from "no scope".
  public static func RawFittedScopeRecord(itemData: InventoryItemData) -> String {
    let gi = GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(gi);
    let transactionSystem: wref<TransactionSystem>;
    let itemId = InventoryItemData.GetID(itemData);
    let weaponData: wref<gameItemData>;
    let attachments: array<ref<InventoryItemAttachments>>;
    let slotId: TweakDBID;
    let innerPart: InnerItemData;
    let innerPartID: ItemID;
    let i: Int32 = 0;

    if !ItemID.IsValid(itemId) || !IsDefined(player) {
      return "";
    }

    transactionSystem = GameInstance.GetTransactionSystem(gi);
    if !IsDefined(transactionSystem) {
      return "";
    }

    weaponData = transactionSystem.GetItemData(player, itemId);
    if !IsDefined(weaponData) {
      return "";
    }

    attachments = InventoryItemData.GetAttachments(itemData);
    while i < ArraySize(attachments) {
      slotId = attachments[i].SlotID;
      if SCPScopeInspector.IsScopeSlot(slotId) && weaponData.HasPartInSlot(slotId) {
        weaponData.GetItemPart(innerPart, slotId);
        innerPartID = InnerItemData.GetItemID(innerPart);
        if ItemID.IsValid(innerPartID) {
          return TDBID.ToStringDEBUG(ItemID.GetTDBID(innerPartID));
        }
      }
      i += 1;
    }

    return "";
  }

  // The scope slots, as the game names them. PowerModule (silencers and muzzle brakes) is
  // deliberately NOT here: every muzzle in the game has exactly one appearance, so there is
  // nothing to offer. Checked against every w_att__power_* .app on 23 Sep.
  public static func IsScopeSlot(slotId: TweakDBID) -> Bool {
    let slotName: String;

    if !TDBID.IsValid(slotId) {
      return false;
    }

    slotName = StrLower(TDBID.ToStringDEBUG(slotId));
    return StrContains(slotName, "scope");
  }

  // The record id of the scope currently fitted to this weapon, or "" for none.
  //
  // Melee weapons fall out of this for free: they have no scope slot, so nothing matches. Their mod
  // slots are Blade_WeaponMod1 and friends, which do not contain "scope". Belt and braces on top of
  // that, the caller also requires the record to be in our catalogue, so a modded scope we have no
  // looks for reports nothing rather than opening an empty picker.
  public static func FittedScopeRecord(itemData: InventoryItemData) -> String {
    let gi = GetGameInstance();
    let player: ref<PlayerPuppet>;
    let transactionSystem: wref<TransactionSystem>;
    let itemId = InventoryItemData.GetID(itemData);
    let weaponData: wref<gameItemData>;
    let attachments: array<ref<InventoryItemAttachments>>;
    let slotId: TweakDBID;
    let innerPart: InnerItemData;
    let innerPartID: ItemID;
    let recordId: String;
    let i: Int32 = 0;

    if !ItemID.IsValid(itemId) {
      return "";
    }

    player = GetPlayer(gi);
    if !IsDefined(player) {
      return "";
    }

    transactionSystem = GameInstance.GetTransactionSystem(gi);
    if !IsDefined(transactionSystem) {
      return "";
    }

    weaponData = transactionSystem.GetItemData(player, itemId);
    if !IsDefined(weaponData) {
      return "";
    }

    attachments = InventoryItemData.GetAttachments(itemData);
    while i < ArraySize(attachments) {
      slotId = attachments[i].SlotID;
      if SCPScopeInspector.IsScopeSlot(slotId) && weaponData.HasPartInSlot(slotId) {
        weaponData.GetItemPart(innerPart, slotId);
        innerPartID = InnerItemData.GetItemID(innerPart);
        if ItemID.IsValid(innerPartID) {
          recordId = TDBID.ToStringDEBUG(ItemID.GetTDBID(innerPartID));
          // Map ANY scope record back to the vanilla one for its model - ours, a vanilla one, or
          // one from another scope mod. The first build only knew about vanilla records and our
          // own, so on Gary's game (Craft All Scope Variants, bought through Virtual Atelier) the
          // fitted scope was `Items.Inepted_w_att_scope_long_04_Neon_1`, nothing matched, and no
          // button ever appeared. See ModelRecordFor.
          recordId = SCPScopeCatalogue.ModelRecordFor(recordId);
          // Tier 5 repair (1.5.1): before 1.5.1 a Tier 5 scope was re-skinned onto the TIER 4 record and
          // only its Quality was copied - Tier 5 label, Tier 4 numbers, perk gone (Madcat221; Gary's cards,
          // 3 Oct). For the models whose Tier 4 record is fixed at Epic, Tier 5 or above means it was the
          // Tier 5 record, so offer the Tier 5 looks: the next skin change puts its real stats back.
          if StrLen(recordId) > 0 && StrLen(SCPScopeCatalogue.TierFiveRepairFor(recordId)) > 0
              && InnerItemData.GetStatValueByType(innerPart, gamedataStatType.Quality) >= 4.0 {
            recordId = SCPScopeCatalogue.TierFiveRepairFor(recordId);
          }
          if StrLen(recordId) > 0 {
            return recordId;
          }
        }
      }
      i += 1;
    }

    return "";
  }

  // "Items.SCP_w_att_scope_long_04__neon1" -> "Items.w_att_scope_long_04".
  // Anything that is not one of ours comes back untouched.
  public static func VanillaScopeId(recordId: String) -> String {
    let prefix: String = "Items.SCP_";
    let parts: array<String>;
    let inner: String;
    let name: String;
    let i: Int32 = 0;

    if !SCPInventoryVariants.BeginsWith(recordId, prefix) {
      return recordId;
    }

    inner = StrMid(recordId, StrLen(prefix), StrLen(recordId) - StrLen(prefix));
    parts = StrSplit(inner, "__");
    if ArraySize(parts) < 2 {
      return recordId;
    }

    // everything before the last separator is the vanilla record name
    while i < ArraySize(parts) - 1 {
      if i > 0 {
        name += "__";
      }
      name += parts[i];
      i += 1;
    }

    return "Items." + name;
  }

  // Which look the fitted scope is wearing right now, or "" if it is still on whatever the game
  // rolled for it. Only our own records say, because only ours pin a tag.
  public static func FittedScopeLook(itemData: InventoryItemData) -> String {
    let gi = GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(gi);
    let transactionSystem: wref<TransactionSystem>;
    let itemId = InventoryItemData.GetID(itemData);
    let weaponData: wref<gameItemData>;
    let attachments: array<ref<InventoryItemAttachments>>;
    let slotId: TweakDBID;
    let innerPart: InnerItemData;
    let innerPartID: ItemID;
    let recordId: String;
    let parts: array<String>;
    let i: Int32 = 0;

    if !ItemID.IsValid(itemId) || !IsDefined(player) {
      return "";
    }

    transactionSystem = GameInstance.GetTransactionSystem(gi);
    if !IsDefined(transactionSystem) {
      return "";
    }

    weaponData = transactionSystem.GetItemData(player, itemId);
    if !IsDefined(weaponData) {
      return "";
    }

    attachments = InventoryItemData.GetAttachments(itemData);
    while i < ArraySize(attachments) {
      slotId = attachments[i].SlotID;
      if SCPScopeInspector.IsScopeSlot(slotId) && weaponData.HasPartInSlot(slotId) {
        weaponData.GetItemPart(innerPart, slotId);
        innerPartID = InnerItemData.GetItemID(innerPart);
        if ItemID.IsValid(innerPartID) {
          let runtime = SCPRuntimeScopeSystem.Get();
          if IsDefined(runtime) {
            let look = runtime.LookName(innerPartID);
            if StrLen(look) > 0 { return look; }
          }
          recordId = TDBID.ToStringDEBUG(ItemID.GetTDBID(innerPartID));
          if SCPInventoryVariants.BeginsWith(recordId, "Items.SCP_") {
            parts = StrSplit(recordId, "__");
            if ArraySize(parts) >= 2 {
              return parts[ArraySize(parts) - 1];
            }
          }
          return "";
        }
      }
      i += 1;
    }

    return "";
  }
}

// 1.7.7 BUILT-IN SIGHTS (jared91124557, 9 Nov: Ambition on a JKE-X2 aims down the iron sights). Some looks have a
// sight built into the gun's model - the Kenshin "spy" look (Ambition) has an Add-Vantage on the frame. The game's own
// iconic that wears such a look carries a HIDDEN part in its Scope slot (tags DummyPart / HideInUI / HideAtVendor, e.g.
// Items.KenshinSpy_scope : Base_Short_Scope), and that part is what moves the aim point up to the built-in sight. A gun
// given one of these looks by a skin change had no such part, so it aimed through the iron sights. swap_engine.lua
// (SwapEngine.sync_hidden_sight) fits the part after every gun swap when the new look needs it and takes it off when
// it does not. Measured 9 Nov from the game's tweak sources (tools\redmod\tweaks): the 13 hidden Scope-slot parts and
// the iconics whose slotPartListPreset fits them (preset -> part -> the .app look it wears):
//   Preset_Kenshin_Spy -> KenshinSpy_scope (spy)          Preset_Grad_Panam(+_Epic/_Legendary) -> Panam_scope (panam)
//   Preset_Grad_Buck(+_Legendary) -> Buck_scope (buck)    Preset_Grad_Scav -> Scav_scope (scav)
//   Preset_Grad_AirDrop -> AirDrop_scope (soviet)         Preset_Nekomata_Breakthrough(+_Legendary) -> Breakthrough_scope
//   Preset_Lexington_Rook -> Rook_scope (rook)            Preset_Lexington_Shooting_Competition -> Lexington_Shooting_Competition_scope (wilson)
//   Preset_MA70_Collectible -> MA70_scope (xmod2)         Preset_Achilles_Collectible -> Achilles_scope (xmod2)
//   Preset_Tactician_Headsman(+_Legendary) -> Headsman_scope (headsman)
//   Preset_Overture_Dante -> Dante_scope (cassidy)        Preset_Ajax_Scene -> Scene_Ajax_Scope (sts_ep1_17, a scene
//   gun's look we do not offer - only its own record, through the preset, gets that part back)
public abstract class SCPHiddenSights {
  // The hidden part a look needs, by the look's .app (appearanceResourceName) + appearance name, or "".
  private static func ForLook(resource: String, look: String) -> String {
    if StrCmp(resource, "Preset_Kenshin_Default") == 0 && StrCmp(look, "spy") == 0 { return "Items.KenshinSpy_scope"; }
    if StrCmp(resource, "Preset_Grad_Default") == 0 {
      if StrCmp(look, "panam") == 0 { return "Items.Panam_scope"; }
      if StrCmp(look, "buck") == 0 { return "Items.Buck_scope"; }
      if StrCmp(look, "scav") == 0 { return "Items.Scav_scope"; }
      if StrCmp(look, "soviet") == 0 { return "Items.AirDrop_scope"; }
      return "";
    }
    if StrCmp(resource, "Preset_Nekomata_Default") == 0 && StrCmp(look, "breakthrough") == 0 { return "Items.Breakthrough_scope"; }
    if StrCmp(resource, "Preset_Base_Lexington") == 0 {
      if StrCmp(look, "rook") == 0 { return "Items.Rook_scope"; }
      if StrCmp(look, "wilson") == 0 { return "Items.Lexington_Shooting_Competition_scope"; }
      return "";
    }
    if StrCmp(resource, "Preset_MA70_Default") == 0 && StrCmp(look, "xmod2") == 0 { return "Items.MA70_scope"; }
    if StrCmp(resource, "Preset_Achilles_Default") == 0 && StrCmp(look, "xmod2") == 0 { return "Items.Achilles_scope"; }
    if StrCmp(resource, "Preset_Tactician_Default") == 0 && StrCmp(look, "headsman") == 0 { return "Items.Headsman_scope"; }
    if StrCmp(resource, "Preset_Overture_Default") == 0 && StrCmp(look, "cassidy") == 0 { return "Items.Dante_scope"; }
    return "";
  }

  // 1.7.7-test2 (Gary: players must know): a built-in-sight look just moved the gun's real scope to the backpack
  // (swap_engine.lua sync_hidden_sight). The picker says so: the line shows when the swap is done - in place if the
  // picker is still open, else the picker opens again on the new gun with it (the Krausser button's way).
  public static func ScopeMovedToBackpack() -> Void {
    SCPHiddenSights.Note("status.sight_scope_moved");
  }

  // 1.7.7-test5 (AUTO-REFIT): the gun left its built-in-sight look, but the scope that look moved off it is on another
  // gun now - it is left there; the player is told to fit one from the backpack.
  public static func ScopeOnAnotherGun() -> Void {
    SCPHiddenSights.Note("status.sight_scope_elsewhere");
  }

  // 1.7.8-test9: the old gun's silencer / muzzle went to the backpack - the new look has a built-in one (the Rook)
  public static func SilencerMovedToBackpack() -> Void {
    SCPHiddenSights.Note("status.silencer_moved");
  }

  // The line is shown when the swap is done (SCPAfterSwap -> the reopened picker / SCPBonusSwapDone), in the amber
  // warning style (test4: Gary was not sure he saw it in the normal small white line). Logged at both ends.
  private static func Note(key: String) -> Void {
    let selection = SCPSelectionService.Get();
    // 1.7.8-test10: one swap can move BOTH (the Rook's Original: built-in sight and built-in silencer) - test9's
    // extras.txt queued status.sight_scope_moved then status.silencer_moved, and the second replaced the first.
    if IsDefined(selection) && Equals(key, "status.silencer_moved") && selection.ReopenStatusIs("status.sight_scope_moved") {
      key = "status.scope_silencer_moved";
    }
    if IsDefined(selection) && selection.HasSelection() {
      selection.SetReopenAfterSwap(key);
      SCPExtras.Log("built-in sight note queued: " + key);
    } else {
      SCPExtras.Log("built-in sight note NOT queued (no selection): " + key);
    }
  }

  public static func IsWarningNote(key: String) -> Bool {
    return Equals(key, "status.sight_scope_moved") || Equals(key, "status.sight_scope_elsewhere")
      || Equals(key, "status.silencer_moved") || Equals(key, "status.scope_silencer_moved");
  }

  // True for a part the game hides (DummyPart): never shown, never carried across a swap, never put in the backpack.
  public static func IsHiddenPart(partRecordId: String) -> Bool {
    let rec: ref<Item_Record> = TweakDBInterface.GetItemRecord(TDBID.Create(partRecordId));
    return IsDefined(rec) && rec.TagsContains(n"DummyPart");
  }

  // The game record of the hidden sight a gun of this record needs in its Scope slot, or "" for none.
  // Our look records (Items.SCP*) by the look they pin; a look record with no look of its own (Items.SCPJ_X__original:
  // the iconic in its own look) and every other record (the game's own, a Give 'Em Guns copy) by the part its preset
  // fits in the Scope slot, when that part is a hidden one.
  public static func PartFor(recordId: String) -> String {
    let id: TweakDBID = TDBID.Create(recordId);
    let rec: ref<Item_Record> = TweakDBInterface.GetItemRecord(id);
    let look: String;
    let part: TweakDBID;
    let partName: String;
    if !IsDefined(rec) {
      return "";
    }
    if StrBeginsWith(recordId, "Items.SCP") {
      look = NameToString(rec.AppearanceName());
      if StrLen(look) > 0 && !Equals(rec.AppearanceName(), n"None") {
        partName = SCPHiddenSights.ForLook(NameToString(rec.AppearanceResourceName()), look);
        if StrLen(partName) > 0 && IsDefined(TweakDBInterface.GetRecord(TDBID.Create(partName))) {
          return partName;
        }
        return "";
      }
    }
    for element in TweakDBInterface.GetForeignKeyArray(id + t".slotPartListPreset") {
      if TweakDBInterface.GetForeignKeyDefault(element + t".slot") == t"AttachmentSlots.Scope" {
        part = TweakDBInterface.GetForeignKeyDefault(element + t".itemPartPreset");
        if TDBID.IsValid(part) {
          partName = TDBID.ToStringDEBUG(part);
          if SCPHiddenSights.IsHiddenPart(partName) {
            return partName;
          }
        }
      }
    }
    return "";
  }
}

