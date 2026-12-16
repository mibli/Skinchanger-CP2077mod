// Gameplay extras (1.5.0, Gary's design 1-2 Oct 2026): three buttons in the picker that only act when pressed.
//
//   TIER 5++          Quality 4 + IsItemPlus 2 (and WasItemUpgraded 10 on an iconic), pinned with saved modifiers
//                     the way swap_engine.lua pins a tier. Proven in game 2 Oct (SCPTest on Gary's DA8 Umbra:
//                     Tier 2 -> 5++, damage 10 -> 33, survives save/load).
//   MOD SLOT - / +    extra mod slots, at most 6 mod slots IN TOTAL on a gun - the gun's own open slots count.
//                     Guns with no mod slots at all (Malorian, HMG...) get them too. Guns only.
//   RESTORE DEFAULT   the original tier comes back; added slots stay and the gun keeps its slot count (1.6.0,
//                     Gary 4 Oct) - see Restore().
//
// How the slots work. A gun's slots come from its record's ItemBlueprint, which is SHARED by a whole class of
// guns - there is no per-item slot list (research 2 Oct, HANDOFF a8). So every ranged gun blueprint gets six
// extra slot elements (SCPExtrasTweak below, slot records in r6/tweaks/skinchangerplus_extras.yaml), and each
// gun SHOWS only as many of them as its owner added. That count lives in SCPExtrasSystem, saved with the game
// (the same way Nova Drops keeps its per-gun data: persistent arrays keyed by ItemID). A skin change makes a new
// item, so swap_engine.lua calls Rekey() to move the entry to it.
//
// The 6 cap is checked live, not only when + is pressed: a workbench upgrade or TIER 5++ can open the gun's own
// second slot, and then one added slot goes (Trim; its mod back to the backpack first) - Gary, 2 Oct.
//
// An extra slot takes the same mods as the gun's own first mod slot (its class + family), so a pistol never gets
// sniper mods; the game's mod list is filtered for that below.

import RedFileSystem.*

public abstract class SCPExtras {
  public static func MaxSlots() -> Int32 {
    return 6;
  }

  // AttachmentSlots.SCP_ExtraMod1..6 (1-based); TDBID.None() outside 1..6.
  public static func ExtraSlotAt(n: Int32) -> TweakDBID {
    switch n {
      case 1: return t"AttachmentSlots.SCP_ExtraMod1";
      case 2: return t"AttachmentSlots.SCP_ExtraMod2";
      case 3: return t"AttachmentSlots.SCP_ExtraMod3";
      case 4: return t"AttachmentSlots.SCP_ExtraMod4";
      case 5: return t"AttachmentSlots.SCP_ExtraMod5";
      case 6: return t"AttachmentSlots.SCP_ExtraMod6";
    }
    return TDBID.None();
  }

  public static func ExtraElementAt(n: Int32) -> TweakDBID {
    switch n {
      case 1: return t"Items.SCP_ExtraMod1Element";
      case 2: return t"Items.SCP_ExtraMod2Element";
      case 3: return t"Items.SCP_ExtraMod3Element";
      case 4: return t"Items.SCP_ExtraMod4Element";
      case 5: return t"Items.SCP_ExtraMod5Element";
      case 6: return t"Items.SCP_ExtraMod6Element";
    }
    return TDBID.None();
  }

  // 1.7.4 (SirLordSilver, Nexus): the same six added slots for MELEE weapons. They are their own slot records
  // (AttachmentSlots.SCP_ExtraModMelee1..6, r6/tweaks/skinchangerplus_extras.yaml) so the game names them like a
  // melee mod slot ("Empty Melee Mod Slot") and only melee mods list them; everything else - the count per item,
  // the 6 cap, undo/redo, RESTORE DEFAULT - is the gun system as it is.
  public static func ExtraMeleeSlotAt(n: Int32) -> TweakDBID {
    switch n {
      case 1: return t"AttachmentSlots.SCP_ExtraModMelee1";
      case 2: return t"AttachmentSlots.SCP_ExtraModMelee2";
      case 3: return t"AttachmentSlots.SCP_ExtraModMelee3";
      case 4: return t"AttachmentSlots.SCP_ExtraModMelee4";
      case 5: return t"AttachmentSlots.SCP_ExtraModMelee5";
      case 6: return t"AttachmentSlots.SCP_ExtraModMelee6";
    }
    return TDBID.None();
  }

  public static func ExtraMeleeElementAt(n: Int32) -> TweakDBID {
    switch n {
      case 1: return t"Items.SCP_ExtraModMelee1Element";
      case 2: return t"Items.SCP_ExtraModMelee2Element";
      case 3: return t"Items.SCP_ExtraModMelee3Element";
      case 4: return t"Items.SCP_ExtraModMelee4Element";
      case 5: return t"Items.SCP_ExtraModMelee5Element";
      case 6: return t"Items.SCP_ExtraModMelee6Element";
    }
    return TDBID.None();
  }

  // The n-th added slot of THIS weapon: the melee set on a melee weapon, the gun set on anything else.
  public static func ExtraSlotFor(itemId: ItemID, n: Int32) -> TweakDBID {
    if SCPExtras.IsMeleeType(RPGManager.GetItemType(itemId)) {
      return SCPExtras.ExtraMeleeSlotAt(n);
    }
    return SCPExtras.ExtraSlotAt(n);
  }

  // 1..6 for one of our slots (gun or melee set), 0 for any other.
  public static func ExtraIndex(slot: TweakDBID) -> Int32 {
    let n: Int32 = 1;
    while n <= SCPExtras.MaxSlots() {
      if slot == SCPExtras.ExtraSlotAt(n) || slot == SCPExtras.ExtraMeleeSlotAt(n) {
        return n;
      }
      n += 1;
    }
    return 0;
  }

  public static func IsMeleeSlot(slot: TweakDBID) -> Bool {
    let n: Int32 = 1;
    while n <= SCPExtras.MaxSlots() {
      if slot == SCPExtras.ExtraMeleeSlotAt(n) {
        return true;
      }
      n += 1;
    }
    return false;
  }

  // The melee kinds the game gives mod slots to (RPGManager.GetModsSlotIDs: Blade / Throwable / Blunt groups).
  // NOT Wea_Fists (knuckles: their blueprint has no mod slot and no mod fits them), NOT Wea_Melee (a boss weapon),
  // and never cyberware (Mantis Blades, Gorilla Arms... are Cyb_* types).
  public static func IsMeleeType(t: gamedataItemType) -> Bool {
    switch t {
      case gamedataItemType.Wea_Katana:
      case gamedataItemType.Wea_Sword:
      case gamedataItemType.Wea_LongBlade:
      case gamedataItemType.Wea_ShortBlade:
      case gamedataItemType.Wea_Machete:
      case gamedataItemType.Wea_Chainsword:
      case gamedataItemType.Wea_Knife:
      case gamedataItemType.Wea_Axe:
      case gamedataItemType.Wea_OneHandedClub:
      case gamedataItemType.Wea_TwoHandedClub:
      case gamedataItemType.Wea_Hammer:
        return true;
    }
    return false;
  }

  public static func IsMeleeItem(itemId: ItemID) -> Bool {
    return SCPExtras.IsMeleeType(RPGManager.GetItemType(itemId));
  }

  // A weapon the MOD SLOTS / MODS buttons work on: a gun or a melee weapon of the kinds above.
  public static func IsExtrasType(t: gamedataItemType) -> Bool {
    return SCPExtras.IsRangedType(t) || SCPExtras.IsMeleeType(t);
  }

  public static func IsExtrasItem(itemId: ItemID) -> Bool {
    return SCPExtras.IsExtrasType(RPGManager.GetItemType(itemId));
  }

  // Status lines that say "gun" or name the scope / muzzle have a "_melee" twin; on a melee weapon the picker
  // shows that one. Every other key is used as it is.
  public static func WeaponKey(key: String, itemId: ItemID) -> String {
    if !SCPExtras.IsMeleeItem(itemId) {
      return key;
    }
    if Equals(key, "status.extras_slots_max") || Equals(key, "status.extras_no_slot")
        || Equals(key, "status.extras_tier_done_trimmed") || Equals(key, "status.mods_nothing")
        || Equals(key, "status.max_all_working") || Equals(key, "status.max_all_done")
        || Equals(key, "status.max_all_nothing") || Equals(key, "status.max_all_already")
        || Equals(key, "status.restore_all_working") || Equals(key, "status.restore_all_done")
        || Equals(key, "status.restore_all_nothing") {
      return key + "_melee";
    }
    return key;
  }

  // The same, for the weapon open in the picker.
  public static func SelectedKey(key: String) -> String {
    let selection: ref<SCPSelectionService> = SCPSelectionService.Get();
    if IsDefined(selection) && selection.HasSelection() {
      return SCPExtras.WeaponKey(key, selection.GetItemId());
    }
    return key;
  }

  public static func IsRangedType(t: gamedataItemType) -> Bool {
    switch t {
      case gamedataItemType.Wea_AssaultRifle:
      case gamedataItemType.Wea_Rifle:
      case gamedataItemType.Wea_SubmachineGun:
      case gamedataItemType.Wea_LightMachineGun:
      case gamedataItemType.Wea_HeavyMachineGun:
      case gamedataItemType.Wea_Handgun:
      case gamedataItemType.Wea_Revolver:
      case gamedataItemType.Wea_PrecisionRifle:
      case gamedataItemType.Wea_SniperRifle:
      case gamedataItemType.Wea_Shotgun:
      case gamedataItemType.Wea_ShotgunDual:
        return true;
    }
    return false;
  }

  public static func IsRangedItem(itemId: ItemID) -> Bool {
    return SCPExtras.IsRangedType(RPGManager.GetItemType(itemId));
  }

  // The gun's own first mod slot by class + family, e.g. AttachmentSlots.Tech_Handgun_WeaponMod1. An extra slot
  // offers the mods that fit this one. Worked out from the record (ItemType + Evolution), not from the gun's
  // slots, because iconic blueprints (Malorian...) have no ordinary mod slot to look at. HMG -> AR/SMG/LMG.
  public static func GroupSlotFor(itemId: ItemID) -> TweakDBID {
    let rec: wref<WeaponItem_Record> = TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(itemId));
    let cls: String = "Power";
    let fam: String = "";
    if !IsDefined(rec) || !IsDefined(rec.ItemType()) {
      return TDBID.None();
    }
    // melee (1.7.4): the group by the weapon's kind, as the game's own slots go (base_melee.tweak: Base_Blade /
    // Base_Blunt / Base_Throwable blueprints; knives and axes are Throwable). Iconic melee weapons (only the iconic
    // mod slot of their own) get the mods of their kind the same way.
    switch rec.ItemType().Type() {
      case gamedataItemType.Wea_Katana:
      case gamedataItemType.Wea_Sword:
      case gamedataItemType.Wea_LongBlade:
      case gamedataItemType.Wea_ShortBlade:
      case gamedataItemType.Wea_Machete:
      case gamedataItemType.Wea_Chainsword:
        return t"AttachmentSlots.Blade_WeaponMod1";
      case gamedataItemType.Wea_Knife:
      case gamedataItemType.Wea_Axe:
        return t"AttachmentSlots.Throwable_WeaponMod1";
      case gamedataItemType.Wea_OneHandedClub:
      case gamedataItemType.Wea_TwoHandedClub:
      case gamedataItemType.Wea_Hammer:
        return t"AttachmentSlots.Blunt_WeaponMod1";
    }
    if IsDefined(rec.Evolution()) {
      if Equals(rec.Evolution().Type(), gamedataWeaponEvolution.Tech) {
        cls = "Tech";
      } else {
        if Equals(rec.Evolution().Type(), gamedataWeaponEvolution.Smart) {
          cls = "Smart";
        }
      }
    }
    switch rec.ItemType().Type() {
      case gamedataItemType.Wea_AssaultRifle:
      case gamedataItemType.Wea_Rifle:
      case gamedataItemType.Wea_SubmachineGun:
      case gamedataItemType.Wea_LightMachineGun:
      case gamedataItemType.Wea_HeavyMachineGun:
        fam = "AR_SMG_LMG";
        break;
      case gamedataItemType.Wea_Handgun:
      case gamedataItemType.Wea_Revolver:
        fam = "Handgun";
        break;
      case gamedataItemType.Wea_PrecisionRifle:
      case gamedataItemType.Wea_SniperRifle:
        fam = "Precision_Sniper_Rifle";
        break;
      case gamedataItemType.Wea_Shotgun:
      case gamedataItemType.Wea_ShotgunDual:
        fam = "Shotgun";
        break;
    }
    if StrLen(fam) == 0 {
      return TDBID.None();
    }
    return TDBID.Create("AttachmentSlots." + cls + "_" + fam + "_WeaponMod1");
  }

  // Which gun a mod list is for. The mod screen asks for an EMPTY SLOT's mods with the empty slot's own (invalid)
  // id, not the gun's (inventoryItemDisplayController.UpdateThisSlotItems -> GetPlayerItemsIDs) - so test3 knew no
  // gun, filtered every mod out and showed "0". The screen's gun is the equipped one the picker works on.
  public static func GunFor(item: ItemID) -> ItemID {
    let selection: ref<SCPSelectionService>;
    if ItemID.IsValid(item) && Equals(RPGManager.GetItemCategory(item), gamedataItemCategory.Weapon) {
      return item;
    }
    selection = SCPSelectionService.Get();
    if IsDefined(selection) && selection.HasSelection() {
      return selection.GetItemId();
    }
    return ItemID.None();
  }

  // A gun's own weapon-mod slot: one the game lists as a mod slot for this kind of gun (RPGManager.GetModsSlotIDs),
  // not ours, not the iconic's dedicated one. test2 matched "WeaponMod" in the slot's NAME and counted 0 on Gary's
  // Krausser Nekomata although it had 2 mods fitted - names are not reliable, the game's own list is.
  public static func IsVanillaModSlot(slot: TweakDBID, modSlots: array<TweakDBID>) -> Bool {
    if SCPExtras.ExtraIndex(slot) > 0 {
      return false;
    }
    if slot == t"AttachmentSlots.IconicWeaponModLegendary" || slot == t"AttachmentSlots.IconicMeleeWeaponMod1" {
      return false;
    }
    return ArrayContains(modSlots, slot);
  }

  // A slot holding a weapon mod right now (any slot but ours and the iconic's), whatever its name.
  public static func HoldsWeaponMod(itemData: wref<gameItemData>, slot: TweakDBID) -> Bool {
    let part: InnerItemData;
    if SCPExtras.ExtraIndex(slot) > 0 || slot == t"AttachmentSlots.IconicWeaponModLegendary" || slot == t"AttachmentSlots.IconicMeleeWeaponMod1" {
      return false;
    }
    if !IsDefined(itemData) || !itemData.HasPartInSlot(slot) {
      return false;
    }
    itemData.GetItemPart(part, slot);
    return RPGManager.IsWeaponMod(InnerItemData.GetItemID(part));
  }

  // One of the gun's own weapon-mod slots that is open (its tier allows it) and empty, and that this mod's record lists
  // in its placementSlots - so MOD SLOT - can move a mod there instead of the backpack. TDBID.None() if there is none.
  public static func EmptyOwnSlotFor(owner: wref<GameObject>, itemId: ItemID, itemData: wref<gameItemData>, mod: ItemID) -> TweakDBID {
    let rec: wref<AttachmentSlot_Record>;
    let placement: array<TweakDBID> = TweakDBInterface.GetForeignKeyArray(ItemID.GetTDBID(mod) + t".placementSlots");
    let slots: array<TweakDBID> = SCPExtras.AllSlotsOn(owner, itemId);
    let modSlots: array<TweakDBID> = RPGManager.GetModsSlotIDs(RPGManager.GetItemType(itemId));
    if !IsDefined(itemData) || !ItemID.IsValid(mod) {
      return TDBID.None();
    }
    for s in slots {
      if SCPExtras.IsVanillaModSlot(s, modSlots) && !itemData.HasPartInSlot(s) && ArrayContains(placement, s) {
        rec = TweakDBInterface.GetAttachmentSlotRecord(s);
        if IsDefined(rec) && (RPGManager.IsSlotAvailable(itemData, rec) || RPGManager.ShouldSlotBeAvailable(owner, itemId, rec)) {
          return s;
        }
      }
    }
    return TDBID.None();
  }

  public static func AllSlotsOn(owner: wref<GameObject>, itemId: ItemID) -> array<TweakDBID> {
    let ts: ref<TransactionSystem>;
    let empty: array<TweakDBID>;
    let used: array<TweakDBID>;
    if !IsDefined(owner) {
      return empty;
    }
    ts = GameInstance.GetTransactionSystem(owner.GetGame());
    ts.GetEmptySlotsOnItem(owner, itemId, empty);
    ts.GetUsedSlotsOnItem(owner, itemId, used);
    for s in used {
      ArrayPush(empty, s);
    }
    return empty;
  }

  // How many of the gun's OWN mod slots are open right now (the second one opens with the tier).
  // Same test the inventory uses (InventoryDataManagerV2.ShouldSlotBeAvailable).
  public static func OpenVanillaSlots(owner: wref<GameObject>, itemId: ItemID) -> Int32 {
    let count: Int32 = 0;
    let itemData: wref<gameItemData>;
    let rec: wref<AttachmentSlot_Record>;
    if !IsDefined(owner) {
      return 0;
    }
    itemData = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    if !IsDefined(itemData) {
      return 0;
    }
    let slots: array<TweakDBID> = SCPExtras.AllSlotsOn(owner, itemId);
    let modSlots: array<TweakDBID> = RPGManager.GetModsSlotIDs(RPGManager.GetItemType(itemId));
    for s in slots {
      if SCPExtras.HoldsWeaponMod(itemData, s) {
        count += 1;
      } else {
        if SCPExtras.IsVanillaModSlot(s, modSlots) {
        rec = TweakDBInterface.GetAttachmentSlotRecord(s);
        if IsDefined(rec) && (RPGManager.IsSlotAvailable(itemData, rec) || RPGManager.ShouldSlotBeAvailable(owner, itemId, rec)) {
          count += 1;
        }
        }
      }
    }
    return count;
  }

  // How many added slots this gun shows: what its owner added, capped so the gun never has more than 6.
  public static func VisibleExtras(owner: wref<GameObject>, itemId: ItemID) -> Int32 {
    let system: ref<SCPExtrasSystem>;
    let stored: Int32;
    if !IsDefined(owner) || !ItemID.IsValid(itemId) {
      return 0;
    }
    system = SCPExtrasSystem.Get(owner.GetGame());
    if !IsDefined(system) {
      return 0;
    }
    stored = system.ExtrasOf(itemId);
    if stored <= 0 {
      return 0;
    }
    return Max(0, Min(stored, SCPExtras.MaxSlots() - SCPExtras.OpenVanillaSlots(owner, itemId)));
  }

  public static func SlotShown(owner: wref<GameObject>, itemId: ItemID, slot: TweakDBID) -> Bool {
    let n: Int32 = SCPExtras.ExtraIndex(slot);
    return n > 0 && n <= SCPExtras.VisibleExtras(owner, itemId);
  }

  // The list without the extra slots this gun does not show.
  public static func FilterSlots(owner: wref<GameObject>, itemId: ItemID, slots: array<TweakDBID>) -> array<TweakDBID> {
    let result: array<TweakDBID>;
    let visible: Int32 = -1;
    let n: Int32;
    for s in slots {
      n = SCPExtras.ExtraIndex(s);
      if n == 0 {
        ArrayPush(result, s);
      } else {
        if visible < 0 {
          visible = SCPExtras.VisibleExtras(owner, itemId);
        }
        if n <= visible {
          ArrayPush(result, s);
        }
      }
    }
    return result;
  }

  // A quest weapon (Crash, Dying Night, Cassidy's revolver, Johnny's Malorian...): the swap engine never replaces it
  // (weapon_data.lua "Blocked: quest weapon") - a quest may still look for that exact gun. Gary, 3 Oct: say so.
  public static func IsQuestWeapon(item: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let itemData: wref<gameItemData>;
    if !IsDefined(player) || !ItemID.IsValid(item) {
      return false;
    }
    itemData = GameInstance.GetTransactionSystem(player.GetGame()).GetItemData(player, item);
    if IsDefined(itemData) && itemData.HasTag(n"Quest") {
      return true;
    }
    // test24 (Gary): Crash still said "Iconic - no variations" - read the record's own tags too
    // (Preset_Overture_River: tags += ["Quest", "IconicWeapon"], inherited by Items.sq029_rivers_gun).
    let rec: wref<Item_Record> = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(item));
    let tags: array<CName>;
    if IsDefined(rec) {
      tags = rec.Tags();
      if ArrayContains(tags, n"Quest") {
        return true;
      }
    }
    return false;
  }

  // 7 Oct 2026 (Gary; promised on Nexus to whiteremorse88): quest guns get the upgrade rows, and the ones no quest
  // needs once you own them get their looks too. Measured in all 13,124 .questphase/.quest/.scene files of the base
  // game and Phantom Liberty (HANDOFF chat 012 "QUEST WEAPONS PLAN"):
  //   Cassidy's revolver (Preset_Overture_Cassidy*)      - no quest file names it                  -> looks
  //   Dying Night (Preset_Lexington_Wilson*, mq011_...)  - only the prologue gun range              -> looks
  //   Crash (Preset_Overture_River*, sq029_rivers_gun)   - River's quests + the apartment gun walls -> looks after sq029_done
  //   Dying Night, prologue copy (Preset_Q001_Lexington, loot q001_wilson_gun - what a fresh game gives; coloneltwitch,
  //   2 Nov) - the q005 cab ride, q105 dollhouse manager, Wilson's gunsmith scene and the q001 bugfix phase only
  //   check "player has it" and then REMOVE its Quest/UnequipBlocked tags; nothing takes, needs or equips it -> looks
  //   (1.7.5; a swapped copy just skips those tag clears, it never had the runtime tags)
  //   q114_cassidy_revolver (removed by ID in q114/q115/q307, epilogue boards check the stash), Preset_Nova_Q000_Nomad
  //   (given + removed by ID in the Nomad prologue), Johnny's Malorian (removed/equipped by ID, one look anyway),
  //   q115_* loadout (checked by its Q115_* tags), mq062_King_Gun (2.5, not iconic-tagged)       -> upgrades only
  // Same lists in weapon_data.lua (QUEST_LOOKS_OK / QUEST_LOOKS_AFTER_RIVER) - keep both in step.
  public static func QuestLooksAllowedFor(vanillaId: String) -> Bool {
    if Equals(vanillaId, "Items.Preset_Overture_Cassidy") || Equals(vanillaId, "Items.Preset_Overture_Cassidy_Legendary")
        || Equals(vanillaId, "Items.Preset_Lexington_Wilson") || Equals(vanillaId, "Items.Preset_Lexington_Wilson_Rare")
        || Equals(vanillaId, "Items.Preset_Lexington_Wilson_Epic") || Equals(vanillaId, "Items.Preset_Lexington_Wilson_Legendary")
        || Equals(vanillaId, "Items.mq011_wilson_gun") || Equals(vanillaId, "Items.Preset_Q001_Lexington") {
      return true;
    }
    if Equals(vanillaId, "Items.Preset_Overture_River") || Equals(vanillaId, "Items.Preset_Overture_River_Legendary")
        || Equals(vanillaId, "Items.sq029_rivers_gun") {
      return SCPExtras.RiverQuestDone();
    }
    return false;
  }

  // River's last quest (Following the River) is over: sq029_conclusion.questphase sets this fact.
  public static func RiverQuestDone() -> Bool {
    return GameInstance.GetQuestsSystem(GetGameInstance()).GetFactStr("sq029_done") > 0;
  }

  // A quest gun whose look must stay as it is: its picker opens for the upgrade rows only, with no Krausser bonus.
  public static func QuestUpgradesOnly(item: ItemID) -> Bool {
    if !SCPExtras.IsQuestWeapon(item) {
      return false;
    }
    return !SCPExtras.QuestLooksAllowedFor(SCPInventoryVariants.VanillaIdFor(TDBID.ToStringDEBUG(ItemID.GetTDBID(item))));
  }

  public static func IsRangedWeapon(item: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let itemData: wref<gameItemData>;
    if !IsDefined(player) || !ItemID.IsValid(item) {
      return false;
    }
    itemData = GameInstance.GetTransactionSystem(player.GetGame()).GetItemData(player, item);
    return IsDefined(itemData) && itemData.HasTag(n"RangedWeapon");
  }

  // Same read as IsRangedWeapon: every melee weapon record has the MeleeWeapon tag (base_melee.tweak).
  public static func IsMeleeWeapon(item: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let itemData: wref<gameItemData>;
    if !IsDefined(player) || !ItemID.IsValid(item) {
      return false;
    }
    itemData = GameInstance.GetTransactionSystem(player.GetGame()).GetItemData(player, item);
    return IsDefined(itemData) && itemData.HasTag(n"MeleeWeapon");
  }

  // The picker opens just for the GUN UPGRADES and ATTACHMENTS rows: a quest weapon that keeps its look, or a weapon
  // with no other look at all (Johnny's Malorian, Jackie's Nue...). 1.6.6 (whiteremorse88, 16 Oct): melee too
  // (Cottonmouth, Fang, Nehan, Tinker Bell...) - on melee only TIER 5++ / UNDO / REDO / RESTORE DEFAULT act; the
  // gun-only buttons are greyed (SkinSwapperMenu.GreyGunOnlyButtons).
  public static func UpgradesOnlyPicker(item: ItemID, hasLooks: Bool) -> Bool {
    if !SCPExtras.IsRangedWeapon(item) && !SCPExtras.IsMeleeWeapon(item) {
      return false;
    }
    return SCPExtras.QuestUpgradesOnly(item) || !hasLooks;
  }

  public static func IsPartRecord(item: ItemID) -> Bool {
    let rec: wref<Item_Record> = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(item));
    return IsDefined(rec) && rec.IsPart();
  }

  public static func HasAnyExtra(slots: array<TweakDBID>) -> Bool {
    for s in slots {
      if SCPExtras.ExtraIndex(s) > 0 {
        return true;
      }
    }
    return false;
  }

  // Does a mod (by its record's placementSlots) belong in one of these slots on this gun? For our slots the
  // answer is "does it fit the gun's own first mod slot".
  public static func PartFits(placement: array<TweakDBID>, slots: array<TweakDBID>, groupSlot: TweakDBID) -> Bool {
    for s in slots {
      if SCPExtras.ExtraIndex(s) > 0 {
        if TDBID.IsValid(groupSlot) && ArrayContains(placement, groupSlot) {
          return true;
        }
      } else {
        if ArrayContains(placement, s) {
          return true;
        }
      }
    }
    return false;
  }

  // r6\storages\shared\SkinChangerPlus.extras.txt - every button press and what it found, so a test can be read
  // from the file instead of guessed from a screenshot.
  // 1.7.6-test2 (Gary's had grown to 2.4 MB): capped. Before a line is added, a file over 512 KB is rolled: its
  // text is copied to SkinChangerPlus.extras.old.txt (replacing the previous .old) and extras.txt starts again, so
  // the two together stay around 1 MB. Nothing in the mod reads either file back (diagnosis only; the swap's own
  // message file is SkinChangerPlus.command.txt, never touched here). Exists() is asked first so GetSize() is only
  // called on a file that is there.
  public static func Log(line: String) -> Void {
    let service = SCPFileSystemService.Get();
    let storage: ref<FileSystemStorage>;
    let file: ref<File>;
    if !IsDefined(service) {
      return;
    }
    storage = service.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.extras.txt");
    if IsDefined(file) {
      if Equals(storage.Exists("SkinChangerPlus.extras.txt"), FileSystemStatus.True)
          && file.GetSize() > Cast<Uint64>(524288) {
        SCPExtras.RollLog(storage, file);
      }
      file.WriteText(line + "\n", FileSystemWriteMode.Append);
    }
  }

  private static func RollLog(storage: ref<FileSystemStorage>, file: ref<File>) -> Void {
    let old: ref<File> = storage.GetFile("SkinChangerPlus.extras.old.txt");
    let kept: Bool = false;
    if IsDefined(old) {
      kept = old.WriteText(file.ReadAsText(), FileSystemWriteMode.Truncate);
    }
    file.WriteText(kept ? "(older lines: SkinChangerPlus.extras.old.txt)\n" : "(older lines dropped - over 512 KB)\n",
      FileSystemWriteMode.Truncate);
  }
}

// Adds the six extra slot elements to every ranged gun blueprint, and the six slots to every ranged weapon mod.
// Runs once at game start, after the yaml records exist.
public class SCPExtrasTweak extends ScriptableTweak {
  protected cb func OnApply() -> Void {
    let done: array<TweakDBID>;
    let rangedSlots: array<TweakDBID>;
    let wrec: wref<WeaponItem_Record>;
    let blueprint: TweakDBID;
    let root: TweakDBID;
    let children: array<TweakDBID>;
    let placement: array<TweakDBID>;
    let isRangedMod: Bool;
    let n: Int32;
    let blueprintsPatched: Int32 = 0;
    let itemsScanned: Int32 = 0;
    let modsPatched: Int32 = 0;

    if !IsDefined(TweakDBInterface.GetRecord(SCPExtras.ExtraElementAt(6))) {
      return;   // the yaml did not load - add nothing rather than slots that point nowhere
    }

    // The 48 vanilla ranged mod slots (3 classes x 4 families x mod 1/2 x plain/collectible; a few don't exist,
    // which costs nothing). A mod that names any of them in placementSlots is a ranged mod. Pushed here one by one:
    // test2 built this list in a helper with array literals and handed it back, and no mod got the new slots
    // (the mod screen showed 0 mods for every added slot; the tweak ran in 69 ms) - see SlotPlus's note.
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Handgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Handgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Handgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Handgun_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Precision_Sniper_Rifle_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Precision_Sniper_Rifle_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Precision_Sniper_Rifle_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Precision_Sniper_Rifle_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Shotgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Shotgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Shotgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Power_Shotgun_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_AR_SMG_LMG_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_AR_SMG_LMG_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_AR_SMG_LMG_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_AR_SMG_LMG_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Handgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Handgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Handgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Handgun_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Precision_Sniper_Rifle_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Precision_Sniper_Rifle_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Precision_Sniper_Rifle_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Precision_Sniper_Rifle_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Shotgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Shotgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Shotgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Tech_Shotgun_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_AR_SMG_LMG_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_AR_SMG_LMG_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_AR_SMG_LMG_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_AR_SMG_LMG_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Handgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Handgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Handgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Handgun_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Precision_Sniper_Rifle_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Precision_Sniper_Rifle_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Precision_Sniper_Rifle_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Precision_Sniper_Rifle_WeaponMod2_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Shotgun_WeaponMod1");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Shotgun_WeaponMod2");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Shotgun_WeaponMod1_Collectible");
    ArrayPush(rangedSlots, t"AttachmentSlots.Smart_Shotgun_WeaponMod2_Collectible");

    for record in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      wrec = record as WeaponItem_Record;
      if IsDefined(wrec) && IsDefined(wrec.ItemType()) && SCPExtras.IsRangedType(wrec.ItemType().Type()) {
        blueprint = TweakDBInterface.GetForeignKeyDefault(record.GetID() + t".blueprint");
        if TDBID.IsValid(blueprint) {
          root = TweakDBInterface.GetForeignKeyDefault(blueprint + t".rootElement");
          if TDBID.IsValid(root) && !ArrayContains(done, root) {
            ArrayPush(done, root);
            children = TweakDBInterface.GetForeignKeyArray(root + t".childElements");
            if !ArrayContains(children, SCPExtras.ExtraElementAt(1)) {
              n = 1;
              while n <= SCPExtras.MaxSlots() {
                ArrayPush(children, SCPExtras.ExtraElementAt(n));
                n += 1;
              }
              TweakDBManager.SetFlat(root + t".childElements", ToVariant(children));
              TweakDBManager.UpdateRecord(root);
              blueprintsPatched += 1;
            }
          }
        }
      }
    }

    for record in TweakDBInterface.GetRecords(n"gamedataItem_Record") {
      itemsScanned += 1;
      placement = TweakDBInterface.GetForeignKeyArray(record.GetID() + t".placementSlots");
      if ArraySize(placement) > 0 && !ArrayContains(placement, SCPExtras.ExtraSlotAt(1)) {
        isRangedMod = false;
        for s in placement {
          if ArrayContains(rangedSlots, s) {
            isRangedMod = true;
          }
        }
        if isRangedMod {
          n = 1;
          while n <= SCPExtras.MaxSlots() {
            ArrayPush(placement, SCPExtras.ExtraSlotAt(n));
            n += 1;
          }
          TweakDBManager.SetFlat(record.GetID() + t".placementSlots", ToVariant(placement));
          TweakDBManager.UpdateRecord(record.GetID());
          modsPatched += 1;
        }
      }
    }

    // What this did, for the picker-open log line (SCPExtrasSystem.LogGun) - the TweakXL log only says it ran.
    TweakDBManager.SetFlat(n"SCPExtras.blueprintsPatched", ToVariant(blueprintsPatched));
    TweakDBManager.SetFlat(n"SCPExtras.itemsScanned", ToVariant(itemsScanned));
    TweakDBManager.SetFlat(n"SCPExtras.modsPatched", ToVariant(modsPatched));

    this.ApplyMelee();
  }

  // 1.7.4: the same for melee weapons, with the melee slot set. Blueprints of the melee kinds in
  // SCPExtras.IsMeleeType only (Base_Blade / Base_Blunt / Base_Throwable, the Collectible ones and
  // Iconic_Melee_Blueprint in the 2.5 tweak sources - no cyberware uses any of them); mods = every item whose
  // placementSlots names one of the 12 vanilla melee mod slots (MeleeMod / Blade_Mod / Blunt_Mod / Throw_Mod and
  // their tiers). Iconic melee mods list only AttachmentSlots.IconicMeleeWeaponMod1 and are not touched.
  private func ApplyMelee() -> Void {
    let done: array<TweakDBID>;
    let meleeSlots: array<TweakDBID>;
    let wrec: wref<WeaponItem_Record>;
    let blueprint: TweakDBID;
    let root: TweakDBID;
    let children: array<TweakDBID>;
    let placement: array<TweakDBID>;
    let isMeleeMod: Bool;
    let n: Int32;
    let blueprintsPatched: Int32 = 0;
    let modsPatched: Int32 = 0;

    if !IsDefined(TweakDBInterface.GetRecord(SCPExtras.ExtraMeleeElementAt(6))) {
      return;   // the yaml's melee records did not load - leave melee weapons exactly as they are
    }

    ArrayPush(meleeSlots, t"AttachmentSlots.Blade_WeaponMod1");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blade_WeaponMod2");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blade_WeaponMod1_Collectible");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blade_WeaponMod2_Collectible");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blunt_WeaponMod1");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blunt_WeaponMod2");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blunt_WeaponMod1_Collectible");
    ArrayPush(meleeSlots, t"AttachmentSlots.Blunt_WeaponMod2_Collectible");
    ArrayPush(meleeSlots, t"AttachmentSlots.Throwable_WeaponMod1");
    ArrayPush(meleeSlots, t"AttachmentSlots.Throwable_WeaponMod2");
    ArrayPush(meleeSlots, t"AttachmentSlots.Throwable_WeaponMod1_Collectible");
    ArrayPush(meleeSlots, t"AttachmentSlots.Throwable_WeaponMod2_Collectible");

    for record in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      wrec = record as WeaponItem_Record;
      if IsDefined(wrec) && IsDefined(wrec.ItemType()) && SCPExtras.IsMeleeType(wrec.ItemType().Type()) {
        blueprint = TweakDBInterface.GetForeignKeyDefault(record.GetID() + t".blueprint");
        if TDBID.IsValid(blueprint) {
          root = TweakDBInterface.GetForeignKeyDefault(blueprint + t".rootElement");
          if TDBID.IsValid(root) && !ArrayContains(done, root) {
            ArrayPush(done, root);
            children = TweakDBInterface.GetForeignKeyArray(root + t".childElements");
            if !ArrayContains(children, SCPExtras.ExtraMeleeElementAt(1)) {
              n = 1;
              while n <= SCPExtras.MaxSlots() {
                ArrayPush(children, SCPExtras.ExtraMeleeElementAt(n));
                n += 1;
              }
              TweakDBManager.SetFlat(root + t".childElements", ToVariant(children));
              TweakDBManager.UpdateRecord(root);
              blueprintsPatched += 1;
            }
          }
        }
      }
    }

    for record in TweakDBInterface.GetRecords(n"gamedataItem_Record") {
      placement = TweakDBInterface.GetForeignKeyArray(record.GetID() + t".placementSlots");
      if ArraySize(placement) > 0 && !ArrayContains(placement, SCPExtras.ExtraMeleeSlotAt(1)) {
        isMeleeMod = false;
        for s in placement {
          if ArrayContains(meleeSlots, s) {
            isMeleeMod = true;
          }
        }
        if isMeleeMod {
          n = 1;
          while n <= SCPExtras.MaxSlots() {
            ArrayPush(placement, SCPExtras.ExtraMeleeSlotAt(n));
            n += 1;
          }
          TweakDBManager.SetFlat(record.GetID() + t".placementSlots", ToVariant(placement));
          TweakDBManager.UpdateRecord(record.GetID());
          modsPatched += 1;
        }
      }
    }

    TweakDBManager.SetFlat(n"SCPExtras.meleeBlueprintsPatched", ToVariant(blueprintsPatched));
    TweakDBManager.SetFlat(n"SCPExtras.meleeModsPatched", ToVariant(modsPatched));
  }
}

// UNDO / REDO for the GUN UPGRADES buttons (Gary, 2 Oct 2026: "6 slots back to 2, then undo should put the gun
// back WITH its mods; + always gives an empty slot; about 6 steps"). A snapshot of one gun: the extras entry, its
// tier values and which mod sits in which mod slot. Session only (not saved): the history is for "oops" moments.
public class SCPGunState extends IScriptable {
  public let hasEntry: Bool;
  public let extra: Int32;
  public let tierSet: Bool;
  public let origQuality: Float;
  public let origPlus: Float;
  public let origUpgraded: Float;
  public let quality: Float;
  public let plus: Float;
  public let upgraded: Float;
  public let slots: array<TweakDBID>;
  public let mods: array<ItemID>;
}

public class SCPGunHistoryStep extends IScriptable {
  public let gun: ItemID;
  public let label: String;
  public let before: ref<SCPGunState>;
  public let after: ref<SCPGunState>;
}

// The per-gun data, saved with the game. Parallel arrays, one entry per gun the extras have touched:
// how many slots were added, and the tier values from before the first change (for RESTORE DEFAULT).
public class SCPExtrasSystem extends ScriptableSystem {
  private persistent let m_ids: array<ItemID>;
  private persistent let m_extra: array<Int32>;
  private persistent let m_tierSet: array<Bool>;
  private persistent let m_quality: array<Float>;
  private persistent let m_plus: array<Float>;
  private persistent let m_upgraded: array<Float>;
  // undo / redo steps, newest last; at most 6 per gun (session only)
  private let m_undo: array<ref<SCPGunHistoryStep>>;
  private let m_redo: array<ref<SCPGunHistoryStep>>;
  // ATTACHMENT TIER 5 (1.6.0): the parts the button upgraded, by item, with the gun they went on and their tier
  // label from before - RESTORE DEFAULT turns back only these, and only while they are still on that gun.
  private persistent let m_partGun: array<ItemID>;
  private persistent let m_partItem: array<ItemID>;
  private persistent let m_partQuality: array<Float>;
  private persistent let m_partPlus: array<Float>;
  // MODS TO MAX (1.6.0): the mods the button upgraded, by item, with the gun they are on and the record they were -
  // RESTORE MODS swaps them back to exactly that record. Own arrays, so saves from before 1.6.0 line up.
  private persistent let m_modGun: array<ItemID>;
  private persistent let m_modItem: array<ItemID>;
  private persistent let m_modFrom: array<TweakDBID>;
  // ORIGINAL LOOK (1.6.0, Gary 4 Oct: RESTORE DEFAULT should put a plain gun's look back too). A plain gun's first look
  // is rolled by the game and nothing recorded it, so from now on the look a gun wore before its FIRST skin change
  // (record + seed - together they pin the look, as UNDO SKIN knows) is kept here, by item, and follows the gun
  // through every later swap (NoteSwap from swap_engine.lua). m_lookNow = it wears that look right now.
  private persistent let m_lookGun: array<ItemID>;
  private persistent let m_lookRecord: array<TweakDBID>;
  private persistent let m_lookSeed: array<Uint32>;
  private persistent let m_lookNow: array<Bool>;
  // 1.7.7 (RESTORE DEFAULT keeps the Krausser bonus): the APPEARANCE that original look was ("pimp1"), when the mod
  // knew it at that first change - a game record + seed does not say, so the bonus button and the picker tell it
  // (NoteWornLook) just before they send the swap. RESTORE DEFAULT on a gun with the bonus then picks the bonus record
  // of that look. Keyed by gun in arrays of their own, so saves from before 1.7.7 line up.
  private persistent let m_lookNameGun: array<ItemID>;
  private persistent let m_lookName: array<CName>;     // CName: a String cannot be persistent
  // 1.7.7-test5 (Gary: AUTO-REFIT): the real scope a built-in-sight look moved to the backpack, per gun, so it goes back
  // on when the gun leaves that look (swap_engine.lua sync_hidden_sight). Follows the gun through swaps (Rekey).
  private persistent let m_sightGun: array<ItemID>;
  private persistent let m_sightScope: array<ItemID>;
  // 1.7.10-test7 TIER GUARD (Nexus bug 1184944, SarSean: re-skinned guns lost their tier after some loads). The tier a
  // gun of ours SHOULD have (Quality, IsItemPlus, WasItemUpgraded), by item, written after every skin change and every
  // tier button. A skin change pins the tier with saved modifiers and takes the record's quality curves off, so the
  // game's own tier fixers - written for guns whose tier comes from those curves - knock it down instead:
  //   stash / car trunk (stash.swift ScaleStashIconicsToPlayerLevel, every opening): an iconic with the tag
  //     StashScaling_Iconic and no ScalingBlocked gets Quality "- WasItemUpgraded / 2" (cancels the curve it no longer has
  //     -> Tier 1), and the new item never had the old one's ScalingBlocked;
  //   picking a gun up (player.swift SetIconicWeaponsTier): an iconic with upgrade count 0 gets Quality - 2 x Quality.
  // TierGuard checks a gun against this list (after a load, when a stash opens, when a gun comes into the backpack, when
  // the picker opens) and puts the tier back if it went DOWN; a higher tier (workbench, another mod) is taken as the new
  // one. Own arrays, so older saves line up.
  private persistent let m_tierGun: array<ItemID>;
  private persistent let m_tierQuality: array<Float>;
  private persistent let m_tierPlus: array<Float>;
  private persistent let m_tierCount: array<Float>;
  private let m_guardLoadDone: Bool;
  private let m_pendingLookGun: ItemID;
  private let m_pendingLookName: String;
  // the last attachment run's counts, for the picker's status line (session only)
  private let m_partsUp: Int32;
  private let m_partsAlready: Int32;
  private let m_partsNone: Int32;
  private let m_partsDown: Int32;
  private let m_partsFailed: Int32;
  private let m_partsKind: String;        // "scope" / "muzzle" (one button each), "" = both
  private let m_partsDir: String;         // "up" / "down"
  private let m_partsUntracked: Int32;    // restore: on the gun, but the button never upgraded it
  private let m_partsMissing: Int32;      // no such part on the gun
  private let m_gunWasMax: Bool;          // MAXIMIZE ALL: the gun was Tier 5++ before the press

  public static func Get(game: GameInstance) -> ref<SCPExtrasSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"SCPExtrasSystem") as SCPExtrasSystem;
  }

  private func Find(itemId: ItemID) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_ids) {
      if this.m_ids[i] == itemId {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  public func ExtrasOf(itemId: ItemID) -> Int32 {
    let i: Int32 = this.Find(itemId);
    return i < 0 ? 0 : this.m_extra[i];
  }

  public func HasEntry(itemId: ItemID) -> Bool {
    return this.Find(itemId) >= 0;
  }

  // A skin change makes a new item (swap_engine.lua, after the old gun is gone). Called from Lua.
  public func Rekey(oldId: ItemID, newId: ItemID) -> Void {
    let i: Int32 = this.Find(oldId);
    this.RekeyTier(oldId, newId);
    for step in this.m_undo {
      if step.gun == oldId { step.gun = newId; }
    }
    for step in this.m_redo {
      if step.gun == oldId { step.gun = newId; }
    }
    if i >= 0 {
      this.m_ids[i] = newId;
      SCPExtras.Log("rekey " + TDBID.ToStringDEBUG(ItemID.GetTDBID(oldId)) + " -> " + TDBID.ToStringDEBUG(ItemID.GetTDBID(newId))
        + " (extras " + IntToString(this.m_extra[i]) + ", tier changed " + ToString(this.m_tierSet[i]) + ")");
    }
    // the gun's upgraded attachments and mods move with it (the swap carries the same part items across)
    let k: Int32 = 0;
    while k < ArraySize(this.m_sightGun) {
      if this.m_sightGun[k] == oldId {
        this.m_sightGun[k] = newId;          // 1.7.7-test5: the scope a built-in sight moved stays this gun's
      }
      k += 1;
    }
    k = 0;
    while k < ArraySize(this.m_partGun) {
      if this.m_partGun[k] == oldId {
        this.m_partGun[k] = newId;
      }
      k += 1;
    }
    k = 0;
    while k < ArraySize(this.m_modGun) {
      if this.m_modGun[k] == oldId {
        this.m_modGun[k] = newId;
      }
      k += 1;
    }
  }

  // 1.7.8-test6 (Jae42 + Gary's test5: after a scope change the gun could not be drawn with its key / the wheel until
  // another gun was picked). test5's re-equip UNEQUIPPED the gun from its weapon slot and EQUIPPED it again, which
  // re-runs HandleEquipWeapon (SetSlotActiveItem + a PSM Equip request) while V had the gun holstered - the equipment
  // data then said "this gun is active" while nothing was in V's hands, and the slot key (GetWeaponSlotItem) and the
  // wheel treated it as already drawn. The game's own scope screen never unequips: ItemModificationSystem.InstallItemPart
  // = ForcePartInSlot on the item data, and a holstered gun is built from that data when it is drawn. So now:
  //   holstered -> nothing is done at all;
  //   in V's hands -> HOLSTER + DRAW with the game's own requests (the same ones the weapon-hide hotkey,
  //   quickSlotsManager.HideWeapon, and the heavy-weapon pickup, PlayerPuppet.OnRequestEquipHeavyWeapon, send). The gun
  //   never leaves its weapon slot, so the slot, the wheel and the last-used gun stay the game's.
  public func HolsterWeapon() -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let es: ref<EquipmentSystem>;
    let req: ref<EquipmentSystemWeaponManipulationRequest>;
    if !IsDefined(player) {
      return false;
    }
    es = EquipmentSystem.GetInstance(player);
    if !IsDefined(es) {
      return false;
    }
    req = new EquipmentSystemWeaponManipulationRequest();
    req.owner = player;
    req.requestType = EquipmentManipulationAction.UnequipWeapon;
    req.equipAnimType = gameEquipAnimationType.Instant;
    es.QueueRequest(req);
    return true;
  }

  public func DrawWeapon(itemId: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let es: ref<EquipmentSystem>;
    let draw: ref<DrawItemRequest>;
    if !IsDefined(player) || !ItemID.IsValid(itemId) {
      return false;
    }
    es = EquipmentSystem.GetInstance(player);
    if !IsDefined(es) {
      return false;
    }
    draw = new DrawItemRequest();
    draw.owner = player;
    draw.itemID = itemId;
    draw.equipAnimationType = gameEquipAnimationType.Default;
    es.QueueRequest(draw);
    return true;
  }

  // 1.7.8-test9 re-equip: what the TransactionSystem has as the active item in V's right-hand attachment slot (the item
  // the hand slot is bound to, model or not): 1 = this gun, 0 = another item, -1 = nothing, -2 = could not read.
  public func HandSlotItemIs(itemId: ItemID) -> Int32 {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let ts: ref<TransactionSystem>;
    let item: ItemID;
    if !IsDefined(player) {
      return -2;
    }
    ts = GameInstance.GetTransactionSystem(GetGameInstance());
    if !IsDefined(ts) {
      return -2;
    }
    item = ts.GetActiveItemInSlot(player, t"AttachmentSlots.WeaponRight");
    if !ItemID.IsValid(item) {
      return -1;
    }
    return item == itemId ? 1 : 0;
  }

  // 1.7.8-test9 re-equip: frees V's right-hand attachment slot when it is still bound to this gun although its model is
  // gone (the item stays in the inventory and in its weapon slot). Only acts on this exact gun.
  public func FreeHandSlot(itemId: ItemID) -> Bool {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let ts: ref<TransactionSystem>;
    if !IsDefined(player) || !ItemID.IsValid(itemId) {
      return false;
    }
    ts = GameInstance.GetTransactionSystem(GetGameInstance());
    if !IsDefined(ts) || ts.GetActiveItemInSlot(player, t"AttachmentSlots.WeaponRight") != itemId {
      return false;
    }
    return ts.RemoveItemFromSlot(player, t"AttachmentSlots.WeaponRight");
  }

  // for the re-equip log: what the equipment data says V's right (or left) hand holds: 1 = this gun, 0 = another gun,
  // -1 = nothing (holstered), -2 = could not read
  public func HandActiveIs(itemId: ItemID, left: Bool) -> Int32 {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let data: ref<EquipmentSystemPlayerData>;
    let item: ItemID;
    if !IsDefined(player) {
      return -2;
    }
    data = EquipmentSystem.GetData(player);
    if !IsDefined(data) {
      return -2;
    }
    item = data.GetSlotActiveItem(left ? EquipmentManipulationRequestSlot.Left : EquipmentManipulationRequestSlot.Right);
    if !ItemID.IsValid(item) {
      return -1;
    }
    return item == itemId ? 1 : 0;
  }

  // 1.7.3 (DuxBarbarorum, 29 Oct: "changing the skin removes mod slots, sometimes just one; adding slots with
  // MOD SLOT + brings them back"). The gun's own open mod slots, read by swap_engine.lua before a skin change.
  public func OwnModSlots(itemId: ItemID) -> Int32 {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    if !IsDefined(player) || !ItemID.IsValid(itemId) {
      return -1;
    }
    return SCPExtras.OpenVanillaSlots(player, itemId);
  }

  // Called from swap_engine.lua at the end of every skin change. The inventory screens draw a gun's tier and mod slots
  // from the UI system's UIInventoryItem, which works both out ONCE when it is made (InventoryItem.swift FetchImmediate
  // -> GetModsManager -> ShouldSlotBeAvailable per slot) and is remade by the game only after a workbench upgrade
  // (uiInventoryScriptableSystem.swift RefreshItem). The new gun's copy can be made while the swap is still running -
  // before its tier was pinned to the old gun's - so it kept the slots of the tier the new gun was rolled with. At a low
  // level that roll is often lower: one or both own slots gone from the screen while the gun really has them (our
  // count said 2). MOD SLOT + "fixed" it because its redraw (SCPAfterExtras) remakes that copy. So: remake it here.
  public func AfterSkinChange(newId: ItemID, slotsBefore: Int32, qualityBefore: Float) -> Void {
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let ui: ref<UIInventoryScriptableSystem>;
    let data: wref<gameItemData>;
    let slotsAfter: Int32;
    let qualityAfter: Float = -1.0;
    let shownBefore: String = "?";
    if !IsDefined(player) || !ItemID.IsValid(newId) {
      return;
    }
    ui = UIInventoryScriptableSystem.GetInstance(player.GetGame());
    if IsDefined(ui) {
      shownBefore = ui.SCPPeekQuality(newId);
      ui.SCPRefreshItem(newId);
    }
    data = GameInstance.GetTransactionSystem(player.GetGame()).GetItemData(player, newId);
    if IsDefined(data) {
      qualityAfter = data.GetStatValueByType(gamedataStatType.Quality);
    }
    slotsAfter = SCPExtras.OpenVanillaSlots(player, newId);
    SCPExtras.Log("skin change -> " + TDBID.ToStringDEBUG(ItemID.GetTDBID(newId)) + ": own mod slots " + IntToString(slotsBefore)
      + " -> " + IntToString(slotsAfter) + ", Quality " + FloatToString(qualityBefore) + " -> " + FloatToString(qualityAfter)
      + ", inventory copy had tier " + shownBefore + " (remade)");
    this.NoteTier(player, newId);           // tier guard: the tier this gun keeps from now on
  }

  // ---- ORIGINAL LOOK bookkeeping (called from swap_engine.lua after every gun swap) ----

  private func FindLook(gun: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_lookGun) {
      if this.m_lookGun[k] == gun {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  public func NoteSwap(oldGun: ItemID, newGun: ItemID, oldRecord: String, oldSeed: Uint32, newRecord: String, newSeed: Uint32) -> Void {
    let k: Int32 = this.FindLook(oldGun);
    let n: Int32 = this.FindLookName(oldGun);
    if n >= 0 {
      this.m_lookNameGun[n] = newGun;       // 1.7.7: the look name follows the gun too
    } else {
      if k < 0 && this.m_pendingLookGun == oldGun && StrLen(this.m_pendingLookName) > 0 {
        ArrayPush(this.m_lookNameGun, newGun);
        ArrayPush(this.m_lookName, StringToName(this.m_pendingLookName));
        SCPExtras.Log("original look name of " + newRecord + ": " + this.m_pendingLookName);
      }
    }
    this.m_pendingLookName = "";
    if k < 0 {
      // the gun's first skin change we see: what it wore until now is its original look
      ArrayPush(this.m_lookGun, newGun);
      ArrayPush(this.m_lookRecord, TDBID.Create(oldRecord));
      ArrayPush(this.m_lookSeed, oldSeed);
      ArrayPush(this.m_lookNow, false);
      k = ArraySize(this.m_lookGun) - 1;
      SCPExtras.Log("original look of " + newRecord + ": " + oldRecord + " seed " + ToString(oldSeed));
    } else {
      this.m_lookGun[k] = newGun;
    }
    this.m_lookNow[k] = StrCmp(TDBID.ToStringDEBUG(this.m_lookRecord[k]), newRecord) == 0 && this.m_lookSeed[k] == newSeed;
  }

  // "" when the mod never changed this gun's look (then an iconic still has its own record to go back to)
  public func OriginalLook(gun: ItemID) -> String {
    let k: Int32 = this.FindLook(gun);
    return k >= 0 ? TDBID.ToStringDEBUG(this.m_lookRecord[k]) : "";
  }

  public func OriginalSeed(gun: ItemID) -> Uint32 {
    let k: Int32 = this.FindLook(gun);
    return k >= 0 ? this.m_lookSeed[k] : 0u;
  }

  private func FindSight(gun: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_sightGun) {
      if this.m_sightGun[k] == gun {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  // 1.7.7-test5: a built-in-sight look just moved this real scope off the gun into the backpack - remember it.
  public func NoteSightScope(gun: ItemID, scope: ItemID) -> Void {
    let k: Int32 = this.FindSight(gun);
    if k >= 0 {
      this.m_sightScope[k] = scope;
    } else {
      ArrayPush(this.m_sightGun, gun);
      ArrayPush(this.m_sightScope, scope);
    }
    SCPExtras.Log("built-in sight: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(scope)) + " moved off "
      + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun)) + " - remembered for the refit");
  }

  public func HasSightScope(gun: ItemID) -> Bool {
    return this.FindSight(gun) >= 0;
  }

  public func SightScopeOf(gun: ItemID) -> ItemID {
    let k: Int32 = this.FindSight(gun);
    let none: ItemID;
    if k >= 0 {
      return this.m_sightScope[k];
    }
    return none;
  }

  public func ClearSightScope(gun: ItemID) -> Void {
    let k: Int32 = this.FindSight(gun);
    if k >= 0 {
      ArrayErase(this.m_sightGun, k);
      ArrayErase(this.m_sightScope, k);
    }
  }

  private func FindLookName(gun: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_lookNameGun) {
      if this.m_lookNameGun[k] == gun {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  // 1.7.7: the look a gun wears right now, told just before a swap is sent - kept only if that swap is the gun's first
  // skin change (NoteSwap), i.e. it names the original look.
  public func NoteWornLook(gun: ItemID, look: String) -> Void {
    if this.FindLook(gun) >= 0 || StrLen(look) == 0 {
      this.m_pendingLookName = "";
      return;
    }
    this.m_pendingLookGun = gun;
    this.m_pendingLookName = look;
  }

  // the appearance of the original look ("pimp1"), or "" when the mod did not know it
  public func OriginalLookName(gun: ItemID) -> String {
    let k: Int32 = this.FindLookName(gun);
    return k >= 0 ? NameToString(this.m_lookName[k]) : "";
  }

  public func WearsOriginalLook(gun: ItemID) -> Bool {
    let k: Int32 = this.FindLook(gun);
    return k >= 0 && this.m_lookNow[k];
  }

  // ---- ATTACHMENT TIER 5 bookkeeping (called from swap_engine.lua) ----

  private func FindPart(part: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_partItem) {
      if this.m_partItem[k] == part {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  // An upgraded part, with its tier label from before. Upgrading it again keeps the FIRST label (that is default).
  public func TrackPart(gun: ItemID, part: ItemID, quality: Float, plus: Float) -> Void {
    let k: Int32 = this.FindPart(part);
    if k >= 0 {
      this.m_partGun[k] = gun;
      return;
    }
    ArrayPush(this.m_partGun, gun);
    ArrayPush(this.m_partItem, part);
    ArrayPush(this.m_partQuality, quality);
    ArrayPush(this.m_partPlus, plus);
    SCPExtras.Log("TIER 5 part " + TDBID.ToStringDEBUG(ItemID.GetTDBID(part)) + " on " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun))
      + " (was Quality " + FloatToString(quality) + ", plus " + FloatToString(plus) + ")");
  }

  // A tracked part was swapped for a new item (its skin changed, or it was upgraded / restored): follow it.
  public func RekeyPart(oldPart: ItemID, newPart: ItemID) -> Void {
    let k: Int32 = this.FindPart(oldPart);
    if k >= 0 {
      this.m_partItem[k] = newPart;
    }
  }

  public func IsTrackedPart(gun: ItemID, part: ItemID) -> Bool {
    let k: Int32 = this.FindPart(part);
    return k >= 0 && this.m_partGun[k] == gun;
  }

  public func TrackedQuality(part: ItemID) -> Float {
    let k: Int32 = this.FindPart(part);
    return k >= 0 ? this.m_partQuality[k] : 0.0;
  }

  public func TrackedPlus(part: ItemID) -> Float {
    let k: Int32 = this.FindPart(part);
    return k >= 0 ? this.m_partPlus[k] : 0.0;
  }

  public func UntrackPart(part: ItemID) -> Void {
    let k: Int32 = this.FindPart(part);
    if k >= 0 {
      ArrayErase(this.m_partGun, k);
      ArrayErase(this.m_partItem, k);
      ArrayErase(this.m_partQuality, k);
      ArrayErase(this.m_partPlus, k);
    }
  }

  // After a restore: whatever this gun's button upgraded and is no longer on it is a normal Tier 5 part now.
  public func ForgetGunParts(gun: ItemID) -> Void {
    let k: Int32 = ArraySize(this.m_partGun) - 1;
    while k >= 0 {
      if this.m_partGun[k] == gun {
        ArrayErase(this.m_partGun, k);
        ArrayErase(this.m_partItem, k);
        ArrayErase(this.m_partQuality, k);
        ArrayErase(this.m_partPlus, k);
      }
      k -= 1;
    }
  }

  // RESTORE SCOPE / RESTORE MUZZLE: like ForgetGunParts, but the other button's upgraded part, still on the gun, stays.
  public func ForgetGunPartsExcept(gun: ItemID, keep: ItemID) -> Void {
    let k: Int32 = ArraySize(this.m_partGun) - 1;
    while k >= 0 {
      if this.m_partGun[k] == gun && this.m_partItem[k] != keep {
        ArrayErase(this.m_partGun, k);
        ArrayErase(this.m_partItem, k);
        ArrayErase(this.m_partQuality, k);
        ArrayErase(this.m_partPlus, k);
      }
      k -= 1;
    }
  }

  // ---- MODS TO MAX bookkeeping (called from swap_engine.lua; record names as text) ----

  private func FindMod(part: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_modItem) {
      if this.m_modItem[k] == part {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  // An upgraded mod and the record it was. Upgrading it again keeps the FIRST record (that is what RESTORE MODS gives back).
  public func TrackMod(gun: ItemID, part: ItemID, fromRecord: String) -> Void {
    let k: Int32 = this.FindMod(part);
    if k >= 0 {
      this.m_modGun[k] = gun;
      return;
    }
    ArrayPush(this.m_modGun, gun);
    ArrayPush(this.m_modItem, part);
    ArrayPush(this.m_modFrom, TDBID.Create(fromRecord));
    SCPExtras.Log("MOD TO MAX " + TDBID.ToStringDEBUG(ItemID.GetTDBID(part)) + " on " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun))
      + " (was " + fromRecord + ")");
  }

  public func RekeyMod(oldPart: ItemID, newPart: ItemID) -> Void {
    let k: Int32 = this.FindMod(oldPart);
    if k >= 0 {
      this.m_modItem[k] = newPart;
    }
  }

  public func IsTrackedMod(gun: ItemID, part: ItemID) -> Bool {
    let k: Int32 = this.FindMod(part);
    return k >= 0 && this.m_modGun[k] == gun;
  }

  public func TrackedModFrom(part: ItemID) -> String {
    let k: Int32 = this.FindMod(part);
    return k >= 0 ? TDBID.ToStringDEBUG(this.m_modFrom[k]) : "";
  }

  public func UntrackMod(part: ItemID) -> Void {
    let k: Int32 = this.FindMod(part);
    if k >= 0 {
      ArrayErase(this.m_modGun, k);
      ArrayErase(this.m_modItem, k);
      ArrayErase(this.m_modFrom, k);
    }
  }

  // After RESTORE MODS: upgraded mods taken off this gun earlier are ordinary mods now.
  public func ForgetGunMods(gun: ItemID) -> Void {
    let k: Int32 = ArraySize(this.m_modGun) - 1;
    while k >= 0 {
      if this.m_modGun[k] == gun {
        ArrayErase(this.m_modGun, k);
        ArrayErase(this.m_modItem, k);
        ArrayErase(this.m_modFrom, k);
      }
      k -= 1;
    }
  }

  public func HasTrackedParts(gun: ItemID) -> Bool {
    for g in this.m_partGun {
      if g == gun {
        return true;
      }
    }
    return false;
  }

  public func SetPartsRun(kind: String, dir: String, up: Int32, already: Int32, none: Int32, down: Int32, failed: Int32,
                          untracked: Int32, missing: Int32) -> Void {
    this.m_partsKind = kind;
    this.m_partsDir = dir;
    this.m_partsUp = up;
    this.m_partsAlready = already;
    this.m_partsNone = none;
    this.m_partsDown = down;
    this.m_partsFailed = failed;
    this.m_partsUntracked = untracked;
    this.m_partsMissing = missing;
  }

  // The status line for the last SCOPE / MUZZLE TIER 5 or RESTORE SCOPE / MUZZLE press ("status.scope_done" ...).
  public func PartsStatus() -> String {
    let kind: String = Equals(this.m_partsKind, "muzzle") ? "muzzle" : "scope";
    if this.m_partsFailed > 0 {
      return SCPLocalization.Text(SCPExtras.SelectedKey("status.parts_failed"));
    }
    // MAXIMIZE ALL: TIER 5++ is done by the picker; this line is about the attachments and mods
    if Equals(this.m_partsKind, "all") && Equals(this.m_partsDir, "down") {
      if this.m_partsDown > 0 {
        return SCPLocalization.Text1(SCPExtras.SelectedKey("status.restore_all_done"), "n", IntToString(this.m_partsDown));
      }
      return SCPLocalization.Text(SCPExtras.SelectedKey("status.restore_all_nothing"));
    }
    if Equals(this.m_partsKind, "all") {
      if this.m_partsUp > 0 {
        return SCPLocalization.Text1(SCPExtras.SelectedKey("status.max_all_done"), "n", IntToString(this.m_partsUp));
      }
      if this.m_gunWasMax {
        return SCPLocalization.Text(SCPExtras.SelectedKey("status.max_all_already"));    // nothing at all changed
      }
      return SCPLocalization.Text(SCPExtras.SelectedKey("status.max_all_nothing"));
    }
    // MODS TO MAX / RESTORE MODS: several mods per press, so the line has a count
    if Equals(this.m_partsKind, "mods") {
      if this.m_partsMissing > 0 {
        return SCPLocalization.Text(SCPExtras.SelectedKey("status.mods_nothing"));
      }
      if Equals(this.m_partsDir, "down") {
        if this.m_partsDown > 0 {
          return SCPLocalization.Text1(SCPExtras.SelectedKey("status.mods_restored"), "n", IntToString(this.m_partsDown));
        }
        return SCPLocalization.Text(SCPExtras.SelectedKey("status.mods_not_upgraded"));
      }
      if this.m_partsUp > 0 {
        return SCPLocalization.Text1(SCPExtras.SelectedKey("status.mods_done"), "n", IntToString(this.m_partsUp));
      }
      if this.m_partsAlready > 0 {
        return SCPLocalization.Text(SCPExtras.SelectedKey("status.mods_already"));
      }
      return SCPLocalization.Text(SCPExtras.SelectedKey("status.mods_none"));
    }
    if this.m_partsMissing > 0 {
      return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_nothing"));
    }
    if Equals(this.m_partsDir, "down") {
      if this.m_partsDown > 0 {
        return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_restored"));
      }
      return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_not_upgraded"));
    }
    if this.m_partsUp > 0 {
      return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_done"));
    }
    if this.m_partsAlready > 0 {
      return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_already"));
    }
    return SCPLocalization.Text(SCPExtras.SelectedKey("status." + kind + "_none"));
  }

  // The entry for this gun, made on the first change with the tier values it has NOW - that is "default".
  private func Ensure(itemId: ItemID, ss: ref<StatsSystem>, sid: StatsObjectID) -> Int32 {
    let i: Int32 = this.Find(itemId);
    if i >= 0 {
      return i;
    }
    ArrayPush(this.m_ids, itemId);
    ArrayPush(this.m_extra, 0);
    ArrayPush(this.m_tierSet, false);
    ArrayPush(this.m_quality, ss.GetStatValue(sid, gamedataStatType.Quality));
    ArrayPush(this.m_plus, ss.GetStatValue(sid, gamedataStatType.IsItemPlus));
    ArrayPush(this.m_upgraded, ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded));
    return ArraySize(this.m_ids) - 1;
  }

  private func Drop(i: Int32) -> Void {
    ArrayErase(this.m_ids, i);
    ArrayErase(this.m_extra, i);
    ArrayErase(this.m_tierSet, i);
    ArrayErase(this.m_quality, i);
    ArrayErase(this.m_plus, i);
    ArrayErase(this.m_upgraded, i);
  }

  // Same pin as swap_engine.lua: drop the saved modifiers, add the value, then correct for any base modifier
  // the record itself carries so the result is exact.
  // The workbench's upgrade preview (UpgradingScreenController, below) pins the tier for a moment the same way.
  public func PreviewPin(ss: ref<StatsSystem>, sid: StatsObjectID, stat: gamedataStatType, value: Float) -> Void {
    this.Pin(ss, sid, stat, value);
  }

  private func Pin(ss: ref<StatsSystem>, sid: StatsObjectID, stat: gamedataStatType, value: Float) -> Void {
    let now: Float;
    ss.RemoveAllModifiers(sid, stat, true);
    ss.AddSavedModifier(sid, RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, value));
    now = ss.GetStatValue(sid, stat);
    if AbsF(now - value) > 0.001 {
      ss.AddSavedModifier(sid, RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, value - now));
    }
  }

  // Takes the part out of a slot; the game puts it in the backpack (the inventory's own Remove request).
  private func Eject(owner: ref<GameObject>, itemId: ItemID, slot: TweakDBID) -> Bool {
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let ims: ref<ItemModificationSystem>;
    let request: ref<RemoveItemPart>;
    if !IsDefined(itemData) || !itemData.HasPartInSlot(slot) {
      return false;
    }
    ims = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"ItemModificationSystem") as ItemModificationSystem;
    if !IsDefined(ims) {
      return false;
    }
    request = new RemoveItemPart();
    request.Set(owner, itemId, slot);
    ims.QueueRequest(request);
    SCPExtras.Log("  mod out of " + TDBID.ToStringDEBUG(slot) + " -> backpack");
    return true;
  }

  // Keeps the gun at 6 mod slots or fewer: if its own slots opened up (tier), added slots go, last first.
  // Returns how many went.
  public func Trim(owner: ref<GameObject>, itemId: ItemID) -> Int32 {
    let i: Int32 = this.Find(itemId);
    let allowed: Int32;
    let n: Int32;
    let removed: Int32 = 0;
    if i < 0 || !IsDefined(owner) {
      return 0;
    }
    allowed = Max(0, SCPExtras.MaxSlots() - SCPExtras.OpenVanillaSlots(owner, itemId));
    if this.m_extra[i] <= allowed {
      return 0;
    }
    n = this.m_extra[i];
    while n > allowed {
      this.Eject(owner, itemId, SCPExtras.ExtraSlotFor(itemId, n));
      n -= 1;
      removed += 1;
    }
    SCPExtras.Log("trim " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": added slots " + IntToString(this.m_extra[i])
      + " -> " + IntToString(allowed) + " (6 in total)");
    this.m_extra[i] = allowed;
    return removed;
  }

  // ItemPlusDPS is the "++" damage bonus (about +26% DPS at 5++). The gun's RECORD works it out from Quality and
  // IsItemPlus with three curve modifiers (base_weapon.tweak: quality_curves plus_quality_to_dps_multiplier /
  // plusplus_to_dps_multiplier (Additive), item_plus_to_dmg_boost (Multiplier)).
  //   test1: RemoveAllModifiers(ItemPlusDPS) to let it recalculate - that removed the record's curves too
  //          (Umbra: ItemPlusDPS 0, DPS 194 where the console test gave 0.264 / 245), and it stayed 0 after a
  //          restart + load, so the removal is saved with the item.
  //   test2: asked RPGManager.CalculateStatModifiers for the expected value - it answered 0 (it reads the curve
  //          inputs from somewhere other than the item), so nothing was fixed.
  // Now: clear it, then put the record's own curve modifiers back as saved modifiers. The game then computes the
  // bonus live from the gun's current tier, exactly as for an untouched gun, and it survives saves. If the record
  // has anything other than plain curves for ItemPlusDPS, nothing is touched.
  private func RebuildItemPlusDPS(owner: ref<GameObject>, itemId: ItemID, ss: ref<StatsSystem>, sid: StatsObjectID) -> Void {
    let rec: wref<Item_Record> = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(itemId));
    let all: array<wref<StatModifier_Record>>;
    let curves: array<wref<CurveStatModifier_Record>>;
    let curve: wref<CurveStatModifier_Record>;
    let refStat: gamedataStatType;
    let modType: gameStatModifierType;
    let before: Float;
    let usable: Bool = true;
    if !IsDefined(rec) {
      return;
    }
    rec.StatModifiers(all);
    for m in all {
      if IsDefined(m) && IsDefined(m.StatType()) && m.StatType().GetID() == t"BaseStats.ItemPlusDPS" {
        curve = m as CurveStatModifier_Record;
        if IsDefined(curve) && IsDefined(curve.RefStat())
           && (curve.RefStat().GetID() == t"BaseStats.Quality" || curve.RefStat().GetID() == t"BaseStats.IsItemPlus")
           && (Equals(m.ModifierType(), n"Additive") || Equals(m.ModifierType(), n"Multiplier")) {
          ArrayPush(curves, curve);
        } else {
          usable = false;
        }
      }
    }
    before = ss.GetStatValue(sid, gamedataStatType.ItemPlusDPS);
    if !usable || ArraySize(curves) == 0 {
      SCPExtras.Log("  ItemPlusDPS " + FloatToString(before) + ": record has " + IntToString(ArraySize(curves))
        + " plain curves (usable " + ToString(usable) + ") - left alone");
      return;
    }
    ss.RemoveAllModifiers(sid, gamedataStatType.ItemPlusDPS, true);
    for c in curves {
      refStat = c.RefStat().GetID() == t"BaseStats.Quality" ? gamedataStatType.Quality : gamedataStatType.IsItemPlus;
      modType = Equals(c.ModifierType(), n"Multiplier") ? gameStatModifierType.Multiplier : gameStatModifierType.Additive;
      ss.AddSavedModifier(sid, RPGManager.CreateStatModifierUsingCurve(gamedataStatType.ItemPlusDPS, modType, refStat,
        StringToName(c.Id()), StringToName(c.Column())));
    }
    SCPExtras.Log("  ItemPlusDPS " + FloatToString(before) + " -> " + FloatToString(ss.GetStatValue(sid, gamedataStatType.ItemPlusDPS))
      + " (" + IntToString(ArraySize(curves)) + " record curves put back), DPS " + FloatToString(ss.GetStatValue(sid, gamedataStatType.DPS)));
  }

  // CaptainXavy (Nexus, 2 Oct): a re-skinned iconic no longer goes up a tier at the workbench. Only iconics can be
  // upgraded, and for them the upgrade count IS the tier: WasItemUpgraded 0 = Tier 1, 1 = 1+, 2 = 2 ... 8 = 5,
  // 9 = 5+, 10 = 5++ (RPGManager.GetItemTierForUpgrades; player.swift SetIconicWeaponsTier makes the count
  // = Quality x 2 + IsItemPlus). The workbench only adds 1 to the count (CraftingSystem.UpgradeItem); the record's
  // curve turns it into Quality. A skin change (swap_engine.lua) pins Quality as a saved number, which removes that
  // curve for good - test21 (Gary's Sovereign): count 1..9, Quality stuck at 0, only the "+" flipping (its curve is
  // put back by the game). So after every workbench upgrade of an iconic: if Quality x 2 + plus is not the count,
  // set both from the count. Guns re-skinned on 1.4.0 get every upgrade they paid for back at their next one.
  public func SyncIconicTier(owner: ref<GameObject>, itemId: ItemID) -> Void {
    let itemData: wref<gameItemData>;
    let ss: ref<StatsSystem>;
    let sid: StatsObjectID;
    let count: Int32;
    let q: Int32;
    let p: Int32;
    if !IsDefined(owner) {
      return;
    }
    itemData = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    if !IsDefined(itemData) || !RPGManager.IsItemIconic(itemData) {
      return;
    }
    ss = GameInstance.GetStatsSystem(owner.GetGame());
    sid = itemData.GetStatsObjectID();
    count = Min(10, Max(0, RoundF(ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded))));
    q = RoundF(ss.GetStatValue(sid, gamedataStatType.Quality));
    p = RoundF(ss.GetStatValue(sid, gamedataStatType.IsItemPlus));
    if q * 2 + p == count {
      SCPExtras.Log("workbench upgrade " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": tier matches the upgrade count - " + this.StatLine(ss, sid));
      return;
    }
    SCPExtras.Log("workbench upgrade " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": tier behind the upgrade count, setting it - before: " + this.StatLine(ss, sid));
    q = Min(4, count / 2);
    p = count - q * 2;
    this.Pin(ss, sid, gamedataStatType.Quality, Cast<Float>(q));
    this.Pin(ss, sid, gamedataStatType.IsItemPlus, Cast<Float>(p));
    this.RebuildItemPlusDPS(owner, itemId, ss, sid);
    SCPExtras.Log("  after: " + this.StatLine(ss, sid));
    this.NoteTier(owner, itemId);
  }

  // ---- TIER GUARD (1.7.10-test7, see m_tierGun) ----

  private func FindTier(gun: ItemID) -> Int32 {
    let k: Int32 = 0;
    while k < ArraySize(this.m_tierGun) {
      if this.m_tierGun[k] == gun {
        return k;
      }
      k += 1;
    }
    return -1;
  }

  public func IsTierTracked(gun: ItemID) -> Bool {
    return this.FindTier(gun) >= 0;
  }

  // Remembers the tier the gun has NOW as the one it should keep. owner = whoever holds it (V or a stash).
  public func NoteTier(owner: ref<GameObject>, gun: ItemID) -> Void {
    let itemData: wref<gameItemData>;
    let ss: ref<StatsSystem>;
    let sid: StatsObjectID;
    let k: Int32;
    if !IsDefined(owner) || !ItemID.IsValid(gun) {
      return;
    }
    itemData = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, gun);
    if !IsDefined(itemData) || !RPGManager.IsItemWeapon(gun) {
      return;
    }
    ss = GameInstance.GetStatsSystem(owner.GetGame());
    sid = itemData.GetStatsObjectID();
    k = this.FindTier(gun);
    if k < 0 {
      // a list that only grows with guns that were sold or dismantled: keep the newest 1000
      if ArraySize(this.m_tierGun) >= 1000 {
        ArrayErase(this.m_tierGun, 0);
        ArrayErase(this.m_tierQuality, 0);
        ArrayErase(this.m_tierPlus, 0);
        ArrayErase(this.m_tierCount, 0);
      }
      ArrayPush(this.m_tierGun, gun);
      ArrayPush(this.m_tierQuality, 0.0);
      ArrayPush(this.m_tierPlus, 0.0);
      ArrayPush(this.m_tierCount, 0.0);
      k = ArraySize(this.m_tierGun) - 1;
    }
    this.m_tierQuality[k] = ss.GetStatValue(sid, gamedataStatType.Quality);
    this.m_tierPlus[k] = ss.GetStatValue(sid, gamedataStatType.IsItemPlus);
    this.m_tierCount[k] = ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded);
  }

  // A skin change made a new item: its guard entry moves with it (Rekey), and AfterSkinChange then writes its tier.
  private func RekeyTier(oldId: ItemID, newId: ItemID) -> Void {
    let k: Int32 = this.FindTier(oldId);
    let n: Int32 = this.FindTier(newId);
    if k < 0 {
      return;
    }
    if n >= 0 {
      ArrayErase(this.m_tierGun, k);
      ArrayErase(this.m_tierQuality, k);
      ArrayErase(this.m_tierPlus, k);
      ArrayErase(this.m_tierCount, k);
      return;
    }
    this.m_tierGun[k] = newId;
  }

  // Checks one gun (held by owner: V or a stash). Tier = Quality x 2 + IsItemPlus (the game's EffectiveTier). Lower than
  // remembered -> Quality, IsItemPlus and the upgrade count go back to the remembered values (same pin as every tier
  // button) and the "++" bonus is rebuilt. Higher -> remembered as the new tier. Returns true when it put a tier back.
  public func TierGuard(owner: ref<GameObject>, gun: ItemID, why: String) -> Bool {
    let k: Int32 = this.FindTier(gun);
    let itemData: wref<gameItemData>;
    let ss: ref<StatsSystem>;
    let sid: StatsObjectID;
    let nowTier: Int32;
    let wantTier: Int32;
    let before: String;
    if k < 0 || !IsDefined(owner) {
      return false;
    }
    itemData = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, gun);
    if !IsDefined(itemData) {
      return false;
    }
    ss = GameInstance.GetStatsSystem(owner.GetGame());
    sid = itemData.GetStatsObjectID();
    nowTier = RoundF(ss.GetStatValue(sid, gamedataStatType.Quality)) * 2 + RoundF(ss.GetStatValue(sid, gamedataStatType.IsItemPlus));
    wantTier = RoundF(this.m_tierQuality[k]) * 2 + RoundF(this.m_tierPlus[k]);
    // 1.7.10-test8: a Quality outside 0..4 or an IsItemPlus outside 0..2 is not a higher tier - the game shows any Quality
    // it has no name for as Common (RPGManager.GetItemQuality: default -> Common), i.e. Tier 1. Test7 took such a value
    // as "went UP" and kept it. Now it counts as a drop and the remembered tier goes back.
    if !SCPExtrasSystem.TierValid(ss.GetStatValue(sid, gamedataStatType.Quality), ss.GetStatValue(sid, gamedataStatType.IsItemPlus)) {
      if !SCPExtrasSystem.TierValid(this.m_tierQuality[k], this.m_tierPlus[k]) {
        return false;     // nothing good to go back to
      }
      nowTier = -1;
    } else {
      if !SCPExtrasSystem.TierValid(this.m_tierQuality[k], this.m_tierPlus[k]) {
        this.NoteTier(owner, gun);
        return false;
      }
    }
    if nowTier == wantTier {
      return false;
    }
    if nowTier > wantTier {
      SCPExtras.Log("tier guard (" + why + ") " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun)) + ": tier went UP "
        + IntToString(wantTier) + " -> " + IntToString(nowTier) + ", kept - " + this.StatLine(ss, sid));
      this.NoteTier(owner, gun);
      return false;
    }
    before = this.StatLine(ss, sid);
    this.Pin(ss, sid, gamedataStatType.WasItemUpgraded, this.m_tierCount[k]);
    this.Pin(ss, sid, gamedataStatType.Quality, this.m_tierQuality[k]);
    this.Pin(ss, sid, gamedataStatType.IsItemPlus, this.m_tierPlus[k]);
    this.RebuildItemPlusDPS(owner, gun, ss, sid);
    SCPExtras.Log("tier guard (" + why + ") " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun)) + ": tier DROPPED "
      + IntToString(wantTier) + " -> " + IntToString(nowTier) + ", put back. before: " + before);
    SCPExtras.Log("  after: " + this.StatLine(ss, sid));
    ModLog(n"SkinChangerPlus", "tier guard (" + why + "): " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun)) + " had dropped from tier "
      + IntToString(wantTier) + " to " + IntToString(nowTier) + " - put back");
    return true;
  }

  // A tier the game can name: Quality 0..4 (Common..Legendary) and IsItemPlus 0..2.
  public static func TierValid(quality: Float, plus: Float) -> Bool {
    let q: Int32 = RoundF(quality);
    let p: Int32 = RoundF(plus);
    return q >= 0 && q <= 4 && p >= 0 && p <= 2;
  }

  // 1.7.10-test8: called by swap_engine.lua at the end of every skin change. One more check of the new gun 1 s later,
  // after the game's pick-up fixers (OnItemAddedToInventory) and the re-equip have run.
  public func GuardSoon(gun: ItemID) -> Void {
    let cb: ref<SCPTierGuardItemCallback>;
    if !ItemID.IsValid(gun) {
      return;
    }
    cb = new SCPTierGuardItemCallback();
    cb.system = this;
    cb.gun = gun;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(cb, 1.0, false);
  }

  public func GuardOneNow(gun: ItemID, why: String) -> Void {
    let player: ref<GameObject> = GetPlayer(this.GetGameInstance());
    if IsDefined(player) && this.FindTier(gun) >= 0 {
      if !this.TierGuard(player, gun, why) {
        SCPExtras.Log("tier guard (" + why + ") " + TDBID.ToStringDEBUG(ItemID.GetTDBID(gun)) + ": tier kept");
      }
    }
  }

  // Every gun on the guard list that this owner (V or a stash) holds. Guns of ours from before 1.7.10 (a look or tier
  // entry, but no guard entry yet) get one from the tier they have now, so they are protected from here on.
  public func GuardAll(owner: ref<GameObject>, why: String) -> Int32 {
    let ts: ref<TransactionSystem>;
    let items: array<wref<gameItemData>>;
    let id: ItemID;
    let fixed: Int32 = 0;
    let checked: Int32 = 0;
    let adopted: Int32 = 0;
    if !IsDefined(owner) {
      return 0;
    }
    ts = GameInstance.GetTransactionSystem(owner.GetGame());
    if !IsDefined(ts) || !ts.GetItemList(owner, items) {
      return 0;
    }
    for data in items {
      if IsDefined(data) {
        id = data.GetID();
        if this.FindTier(id) >= 0 {
          checked += 1;
          if this.TierGuard(owner, id, why) {
            fixed += 1;
          }
        } else {
          if (this.FindLook(id) >= 0 || this.Find(id) >= 0) && RPGManager.IsItemWeapon(id) {
            this.NoteTier(owner, id);
            adopted += 1;
          }
        }
      }
    }
    if checked > 0 || adopted > 0 {
      SCPExtras.Log("tier guard (" + why + "): " + IntToString(checked) + " gun(s) checked, " + IntToString(fixed)
        + " put back, " + IntToString(adopted) + " added to the list");
    }
    return fixed;
  }

  // After a load: V's guns, once per session, a moment after V is in the world (the stats are there by then).
  private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    let cb: ref<SCPTierGuardCallback>;
    this.m_guardLoadDone = false;
    cb = new SCPTierGuardCallback();
    cb.system = this;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(cb, 3.0, false);
  }

  public func GuardAfterLoad() -> Void {
    let player: ref<GameObject> = GetPlayer(this.GetGameInstance());
    if this.m_guardLoadDone || !IsDefined(player) {
      return;
    }
    this.m_guardLoadDone = true;
    this.GuardAll(player, "load");
  }

  // Console test (TESTS): GetMod("SkinChangerPlus") cannot reach this - use Game.GetScriptableSystemsContainer()
  // :Get("SCPExtrasSystem"):GuardNow() in CET. Checks V's guns and prints the result.
  public func GuardNow() -> Int32 {
    let player: ref<GameObject> = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return -1;
    }
    return this.GuardAll(player, "console");
  }

  // Picker open: a gun whose tier the extras changed gets its "++" bonus checked (repairs test1's Umbra too).
  public func Heal(owner: ref<GameObject>, itemId: ItemID) -> Void {
    let i: Int32 = this.Find(itemId);
    let itemData: wref<gameItemData>;
    if IsDefined(owner) {
      this.TierGuard(owner, itemId, "picker");
    }
    if i < 0 || !this.m_tierSet[i] || !IsDefined(owner) {
      return;
    }
    itemData = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    if IsDefined(itemData) {
      SCPExtras.Log("heal " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)));
      this.RebuildItemPlusDPS(owner, itemId, GameInstance.GetStatsSystem(owner.GetGame()), itemData.GetStatsObjectID());
    }
  }

  private func StatLine(ss: ref<StatsSystem>, sid: StatsObjectID) -> String {
    return "Quality " + FloatToString(ss.GetStatValue(sid, gamedataStatType.Quality))
      + ", plus " + FloatToString(ss.GetStatValue(sid, gamedataStatType.IsItemPlus))
      + ", EffectiveTier " + FloatToString(ss.GetStatValue(sid, gamedataStatType.EffectiveTier))
      + ", upgraded " + FloatToString(ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded))
      + ", ItemPlusDPS " + FloatToString(ss.GetStatValue(sid, gamedataStatType.ItemPlusDPS))
      + ", DPS " + FloatToString(ss.GetStatValue(sid, gamedataStatType.DPS));
  }

  // ---- the buttons. Each returns the status text key for the picker.

  // MAXIMIZE ALL asks before it starts, so its line can say "everything was already at its maximum" (Gary, 4 Oct).
  public func IsMaxTier(owner: ref<GameObject>, itemId: ItemID) -> Bool {
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    if !IsDefined(itemData) {
      return false;
    }
    return ss.GetStatValue(itemData.GetStatsObjectID(), gamedataStatType.Quality) >= 3.99
      && ss.GetStatValue(itemData.GetStatsObjectID(), gamedataStatType.IsItemPlus) >= 1.99;
  }

  public func SetGunWasMax(value: Bool) -> Void {
    this.m_gunWasMax = value;
  }

  public func TierUp(owner: ref<GameObject>, itemId: ItemID) -> String {
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    let sid: StatsObjectID;
    let i: Int32;
    let iconic: Bool;
    if !IsDefined(itemData) {
      return "status.extras_failed";
    }
    sid = itemData.GetStatsObjectID();
    if ss.GetStatValue(sid, gamedataStatType.Quality) >= 3.99 && ss.GetStatValue(sid, gamedataStatType.IsItemPlus) >= 1.99 {
      return "status.extras_tier_already";
    }
    iconic = RPGManager.IsItemIconic(itemData);
    SCPExtras.Log("TIER 5++ " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + (iconic ? " (iconic)" : "") + " before: " + this.StatLine(ss, sid));
    i = this.Ensure(itemId, ss, sid);
    this.m_tierSet[i] = true;
    if iconic {
      this.Pin(ss, sid, gamedataStatType.WasItemUpgraded, 10.0);   // the workbench's own count, at its 5++ value
    }
    this.Pin(ss, sid, gamedataStatType.Quality, 4.0);
    this.Pin(ss, sid, gamedataStatType.IsItemPlus, 2.0);
    this.RebuildItemPlusDPS(owner, itemId, ss, sid);
    SCPExtras.Log("  after: " + this.StatLine(ss, sid));
    this.NoteTier(owner, itemId);
    if this.Trim(owner, itemId) > 0 {
      return "status.extras_tier_done_trimmed";
    }
    return "status.extras_tier_done";
  }

  public func SlotPlus(owner: ref<GameObject>, itemId: ItemID) -> String {
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    let open: Int32;
    let visible: Int32;
    let i: Int32;
    if !IsDefined(itemData) {
      return "status.extras_failed";
    }
    if !SCPExtras.IsExtrasItem(itemId) {
      return "status.extras_no_slots_here";
    }
    open = SCPExtras.OpenVanillaSlots(owner, itemId);
    visible = SCPExtras.VisibleExtras(owner, itemId);
    if open + visible >= SCPExtras.MaxSlots() {
      return "status.extras_slots_max";
    }
    // the slot must really be on the gun (its blueprint patched at start-up) - else say so, change nothing.
    // The list goes into a local FIRST: test1 (2 Oct) passed the function's result straight into ArrayContains
    // and it answered "not there" for every gun, while the same check through a local (LogGun) found all 6.
    // Same lesson as SkinScopeCatalogue.LookCountFor: don't hand a returned array straight to an intrinsic.
    let onGun: array<TweakDBID> = SCPExtras.AllSlotsOn(owner, itemId);
    let wanted: TweakDBID = SCPExtras.ExtraSlotFor(itemId, visible + 1);
    if !ArrayContains(onGun, wanted) {
      SCPExtras.Log("MOD SLOT + " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": slot " + IntToString(visible + 1)
        + " is NOT on this gun (" + IntToString(ArraySize(onGun)) + " slots on it)");
      return "status.extras_no_slot";
    }
    i = this.Ensure(itemId, ss, itemData.GetStatsObjectID());
    this.m_extra[i] = visible + 1;
    SCPExtras.Log("MOD SLOT + " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": own open slots " + IntToString(open)
      + ", added " + IntToString(visible + 1) + ", mods fit like " + TDBID.ToStringDEBUG(SCPExtras.GroupSlotFor(itemId)));
    return "status.extras_slot_added";
  }

  public func SlotMinus(owner: ref<GameObject>, itemId: ItemID) -> String {
    let visible: Int32 = SCPExtras.VisibleExtras(owner, itemId);
    let i: Int32 = this.Find(itemId);
    if !SCPExtras.IsExtrasItem(itemId) {
      return "status.extras_no_slots_here";
    }
    if visible <= 0 || i < 0 {
      return "status.extras_slots_none";
    }
    // The last added slot goes. If it holds a mod and another added slot is empty, the mod moves into that empty
    // slot first, so the empty slot is the one that effectively goes (Gary, 4 Oct). Only when every added slot is
    // full does the mod go to the backpack, as before.
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let last: TweakDBID = SCPExtras.ExtraSlotFor(itemId, visible);
    let moved: Bool = false;
    if IsDefined(itemData) && itemData.HasPartInSlot(last) {
      let part: InnerItemData;
      itemData.GetItemPart(part, last);
      let mod: ItemID = InnerItemData.GetItemID(part);
      let target: TweakDBID = TDBID.None();
      let k: Int32 = visible - 1;
      while k >= 1 && itemData.HasPartInSlot(SCPExtras.ExtraSlotFor(itemId, k)) {
        k -= 1;
      }
      if k >= 1 {
        target = SCPExtras.ExtraSlotFor(itemId, k);
      } else {
        // test10 (Gary): the empty slot was one of the gun's OWN slots - use it too, if the mod fits there
        target = SCPExtras.EmptyOwnSlotFor(owner, itemId, itemData, mod);
      }
      this.Eject(owner, itemId, last);
      if TDBID.IsValid(target) && ItemID.IsValid(mod) {
        this.Install(owner, itemId, mod, target);
        moved = true;
      }
    }
    this.m_extra[i] = visible - 1;
    SCPExtras.Log("MOD SLOT - " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + ": added " + IntToString(visible - 1)
      + (moved ? " (its mod moved to an empty slot)" : ""));
    if this.m_extra[i] == 0 && !this.m_tierSet[i] {
      this.Drop(i);
    }
    return moved ? "status.extras_slot_removed_moved" : "status.extras_slot_removed";
  }

  // RESTORE DEFAULT (Gary, 4 Oct test8): the gun's tier goes back - nothing else. Slots the player added STAY, and the
  // gun keeps showing as many mod slots as before: a lower tier can close the gun's own second slot, so when the player
  // has added slots, one more added slot opens for each own slot that closes and the mod in it moves there (not to the
  // backpack). A gun with no added slots restores the plain way (its closing own slot's mod goes to the backpack).
  // Before test9 this also removed every added slot (mods to the backpack).
  public func Restore(owner: ref<GameObject>, itemId: ItemID) -> String {
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    let i: Int32 = this.Find(itemId);
    let sid: StatsObjectID;
    let rec: wref<AttachmentSlot_Record>;
    let shownBefore: Int32;
    let openBefore: Int32;
    let closing: array<TweakDBID>;
    let moving: array<ItemID>;
    let part: InnerItemData;
    let k: Int32;
    if i < 0 || !this.m_tierSet[i] {
      return "status.extras_nothing";
    }
    if !IsDefined(itemData) {
      return "status.extras_failed";
    }
    sid = itemData.GetStatsObjectID();
    SCPExtras.Log("RESTORE " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + " before: " + this.StatLine(ss, sid));
    openBefore = SCPExtras.OpenVanillaSlots(owner, itemId);
    shownBefore = openBefore + SCPExtras.VisibleExtras(owner, itemId);
    // 1. the tier from before the first change
    this.Pin(ss, sid, gamedataStatType.WasItemUpgraded, this.m_upgraded[i]);
    this.Pin(ss, sid, gamedataStatType.Quality, this.m_quality[i]);
    this.Pin(ss, sid, gamedataStatType.IsItemPlus, this.m_plus[i]);
    this.RebuildItemPlusDPS(owner, itemId, ss, sid);
    this.NoteTier(owner, itemId);
    this.m_tierSet[i] = false;
    // 2. the gun's own slots that the lower tier closes (the ones still holding a mod count as open until it leaves)
    let slots: array<TweakDBID> = SCPExtras.AllSlotsOn(owner, itemId);
    let modSlots: array<TweakDBID> = RPGManager.GetModsSlotIDs(RPGManager.GetItemType(itemId));
    for s in slots {
      if SCPExtras.IsVanillaModSlot(s, modSlots) {
        rec = TweakDBInterface.GetAttachmentSlotRecord(s);
        if IsDefined(rec) && !RPGManager.IsSlotAvailable(itemData, rec) && !RPGManager.ShouldSlotBeAvailable(owner, itemId, rec) {
          ArrayPush(closing, s);
        }
      }
    }
    // 3. each closing slot's mod comes out; with added slots, an added slot replaces it and the mod moves in
    for s in closing {
      let mod: ItemID;
      if itemData.HasPartInSlot(s) {
        itemData.GetItemPart(part, s);
        mod = InnerItemData.GetItemID(part);
      }
      this.Eject(owner, itemId, s);
      ArrayPush(moving, mod);
    }
    if this.m_extra[i] > 0 && ArraySize(closing) > 0 {
      let target: Int32 = Min(SCPExtras.MaxSlots(), Max(this.m_extra[i], shownBefore - (openBefore - ArraySize(closing))));
      k = 0;
      while this.m_extra[i] < target && k < ArraySize(moving) {
        this.m_extra[i] += 1;
        if ItemID.IsValid(moving[k]) {
          this.Install(owner, itemId, moving[k], SCPExtras.ExtraSlotFor(itemId, this.m_extra[i]));
        }
        k += 1;
      }
      SCPExtras.Log("  kept " + IntToString(shownBefore) + " slots: added slots now " + IntToString(this.m_extra[i]));
    }
    if this.m_extra[i] == 0 {
      this.Drop(i);
    }
    SCPExtras.Log("  after: " + this.StatLine(ss, sid));
    return "status.extras_restored";
  }

  // ---- undo / redo

  // The gun as it is now: entry, tier values, and the mod in each mod slot it SHOWS (an open own slot, or one of
  // the added slots it has). A slot it does not show is recorded empty - its mod is on the way to the backpack.
  public func Capture(owner: ref<GameObject>, itemId: ItemID) -> ref<SCPGunState> {
    let state: ref<SCPGunState> = new SCPGunState();
    let ts: ref<TransactionSystem> = GameInstance.GetTransactionSystem(owner.GetGame());
    let itemData: wref<gameItemData> = ts.GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    let i: Int32 = this.Find(itemId);
    let all: array<TweakDBID>;
    let modSlots: array<TweakDBID>;
    let rec: wref<AttachmentSlot_Record>;
    let part: InnerItemData;
    let shown: Bool;
    let n: Int32;
    if !IsDefined(itemData) {
      return null;
    }
    state.hasEntry = i >= 0;
    if state.hasEntry {
      state.extra = this.m_extra[i];
      state.tierSet = this.m_tierSet[i];
      state.origQuality = this.m_quality[i];
      state.origPlus = this.m_plus[i];
      state.origUpgraded = this.m_upgraded[i];
    }
    state.quality = ss.GetStatValue(itemData.GetStatsObjectID(), gamedataStatType.Quality);
    state.plus = ss.GetStatValue(itemData.GetStatsObjectID(), gamedataStatType.IsItemPlus);
    state.upgraded = ss.GetStatValue(itemData.GetStatsObjectID(), gamedataStatType.WasItemUpgraded);
    all = SCPExtras.AllSlotsOn(owner, itemId);
    modSlots = RPGManager.GetModsSlotIDs(RPGManager.GetItemType(itemId));
    for s in all {
      n = SCPExtras.ExtraIndex(s);
      if n > 0 || SCPExtras.IsVanillaModSlot(s, modSlots) {
        if n > 0 {
          shown = n <= SCPExtras.VisibleExtras(owner, itemId);
        } else {
          rec = TweakDBInterface.GetAttachmentSlotRecord(s);
          shown = IsDefined(rec) && (RPGManager.IsSlotAvailable(itemData, rec) || RPGManager.ShouldSlotBeAvailable(owner, itemId, rec));
        }
        ArrayPush(state.slots, s);
        if shown && itemData.HasPartInSlot(s) {
          itemData.GetItemPart(part, s);
          ArrayPush(state.mods, InnerItemData.GetItemID(part));
        } else {
          ArrayPush(state.mods, ItemID.None());
        }
      }
    }
    return state;
  }

  private func Install(owner: ref<GameObject>, itemId: ItemID, mod: ItemID, slot: TweakDBID) -> Void {
    let ims: ref<ItemModificationSystem> = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"ItemModificationSystem") as ItemModificationSystem;
    let request: ref<InstallItemPart>;
    if !IsDefined(ims) {
      return;
    }
    request = new InstallItemPart();
    request.Set(owner, itemId, mod, slot);
    ims.QueueRequest(request);
    SCPExtras.Log("  mod back into " + TDBID.ToStringDEBUG(slot));
  }

  // Puts the gun back to a snapshot: entry, tier, then mods (removals first, then fittings). A mod that is no
  // longer in the backpack (sold, dismantled) is skipped and its slot stays empty - never conjured up.
  private func Apply(owner: ref<GameObject>, itemId: ItemID, state: ref<SCPGunState>) -> Void {
    let ts: ref<TransactionSystem> = GameInstance.GetTransactionSystem(owner.GetGame());
    let itemData: wref<gameItemData> = ts.GetItemData(owner, itemId);
    let ss: ref<StatsSystem> = GameInstance.GetStatsSystem(owner.GetGame());
    let sid: StatsObjectID;
    let i: Int32;
    let k: Int32;
    let part: InnerItemData;
    let current: array<ItemID>;
    let onGun: array<ItemID>;
    let tierMoved: Bool = false;
    if !IsDefined(itemData) || !IsDefined(state) {
      return;
    }
    sid = itemData.GetStatsObjectID();
    // 1. entry
    i = this.Find(itemId);
    if state.hasEntry {
      if i < 0 {
        ArrayPush(this.m_ids, itemId);
        ArrayPush(this.m_extra, 0);
        ArrayPush(this.m_tierSet, false);
        ArrayPush(this.m_quality, 0.0);
        ArrayPush(this.m_plus, 0.0);
        ArrayPush(this.m_upgraded, 0.0);
        i = ArraySize(this.m_ids) - 1;
      }
      this.m_extra[i] = state.extra;
      this.m_tierSet[i] = state.tierSet;
      this.m_quality[i] = state.origQuality;
      this.m_plus[i] = state.origPlus;
      this.m_upgraded[i] = state.origUpgraded;
    } else {
      if i >= 0 {
        this.Drop(i);
      }
    }
    // 2. tier (only what differs)
    if AbsF(ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded) - state.upgraded) > 0.001 {
      this.Pin(ss, sid, gamedataStatType.WasItemUpgraded, state.upgraded);
      tierMoved = true;
    }
    if AbsF(ss.GetStatValue(sid, gamedataStatType.Quality) - state.quality) > 0.001 {
      this.Pin(ss, sid, gamedataStatType.Quality, state.quality);
      tierMoved = true;
    }
    if AbsF(ss.GetStatValue(sid, gamedataStatType.IsItemPlus) - state.plus) > 0.001 {
      this.Pin(ss, sid, gamedataStatType.IsItemPlus, state.plus);
      tierMoved = true;
    }
    if tierMoved {
      this.RebuildItemPlusDPS(owner, itemId, ss, sid);
      this.NoteTier(owner, itemId);
    }
    // 3. mods: what is in each recorded slot now
    k = 0;
    while k < ArraySize(state.slots) {
      if itemData.HasPartInSlot(state.slots[k]) {
        itemData.GetItemPart(part, state.slots[k]);
        ArrayPush(current, InnerItemData.GetItemID(part));
        ArrayPush(onGun, InnerItemData.GetItemID(part));
      } else {
        ArrayPush(current, ItemID.None());
      }
      k += 1;
    }
    k = 0;
    while k < ArraySize(state.slots) {
      if ItemID.IsValid(current[k]) && current[k] != state.mods[k] {
        this.Eject(owner, itemId, state.slots[k]);
      }
      k += 1;
    }
    k = 0;
    while k < ArraySize(state.slots) {
      if ItemID.IsValid(state.mods[k]) && current[k] != state.mods[k] {
        if ts.HasItem(owner, state.mods[k]) || ArrayContains(onGun, state.mods[k]) {
          this.Install(owner, itemId, state.mods[k], state.slots[k]);
        } else {
          SCPExtras.Log("  mod for " + TDBID.ToStringDEBUG(state.slots[k]) + " is gone from the backpack - slot left empty");
        }
      }
      k += 1;
    }
  }

  private func CountSteps(gun: ItemID) -> Int32 {
    let n: Int32 = 0;
    for step in this.m_undo {
      if step.gun == gun { n += 1; }
    }
    return n;
  }

  // After a button that changed the gun: remember it (6 per gun), and a new change forgets that gun's redo steps.
  public func Record(gun: ItemID, label: String, before: ref<SCPGunState>, after: ref<SCPGunState>) -> Void {
    let step: ref<SCPGunHistoryStep>;
    let i: Int32;
    if !IsDefined(before) || !IsDefined(after) {
      return;
    }
    i = ArraySize(this.m_redo) - 1;
    while i >= 0 {
      if this.m_redo[i].gun == gun { ArrayErase(this.m_redo, i); }
      i -= 1;
    }
    step = new SCPGunHistoryStep();
    step.gun = gun;
    step.label = label;
    step.before = before;
    step.after = after;
    ArrayPush(this.m_undo, step);
    while this.CountSteps(gun) > 6 {
      i = 0;
      while i < ArraySize(this.m_undo) && this.m_undo[i].gun != gun {
        i += 1;
      }
      ArrayErase(this.m_undo, i);
    }
  }

  // UNDO / REDO: the newest step of THIS gun. Returns the status text key.
  public func Undo(owner: ref<GameObject>, itemId: ItemID) -> String {
    let i: Int32 = ArraySize(this.m_undo) - 1;
    let step: ref<SCPGunHistoryStep>;
    while i >= 0 && this.m_undo[i].gun != itemId {
      i -= 1;
    }
    if i < 0 {
      return "status.extras_undo_none";
    }
    step = this.m_undo[i];
    ArrayErase(this.m_undo, i);
    SCPExtras.Log("UNDO " + step.label + " on " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)));
    this.Apply(owner, itemId, step.before);
    ArrayPush(this.m_redo, step);
    return "status.extras_undone";
  }

  public func Redo(owner: ref<GameObject>, itemId: ItemID) -> String {
    let i: Int32 = ArraySize(this.m_redo) - 1;
    let step: ref<SCPGunHistoryStep>;
    while i >= 0 && this.m_redo[i].gun != itemId {
      i -= 1;
    }
    if i < 0 {
      return "status.extras_redo_none";
    }
    step = this.m_redo[i];
    ArrayErase(this.m_redo, i);
    SCPExtras.Log("REDO " + step.label + " on " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)));
    this.Apply(owner, itemId, step.after);
    ArrayPush(this.m_undo, step);
    return "status.extras_redone";
  }

  // What the picker shows: "Mod slots: n of 6".
  public func SlotCount(owner: ref<GameObject>, itemId: ItemID) -> Int32 {
    return SCPExtras.OpenVanillaSlots(owner, itemId) + SCPExtras.VisibleExtras(owner, itemId);
  }

  // Written when the picker opens, so a test shows what the gun has before anything is pressed.
  public func LogGun(owner: ref<GameObject>, itemId: ItemID) -> Void {
    let all: array<TweakDBID> = SCPExtras.AllSlotsOn(owner, itemId);
    let onGun: Int32 = 0;
    let n: Int32 = 1;
    while n <= SCPExtras.MaxSlots() {
      if ArrayContains(all, SCPExtras.ExtraSlotFor(itemId, n)) {
        onGun += 1;
      }
      n += 1;
    }
    SCPExtras.Log("picker open: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(itemId)) + " - own open mod slots "
      + IntToString(SCPExtras.OpenVanillaSlots(owner, itemId)) + ", added (saved) " + IntToString(this.ExtrasOf(itemId))
      + ", shown " + IntToString(SCPExtras.VisibleExtras(owner, itemId)) + ", extra slots on the gun " + IntToString(onGun) + " of 6"
      + ", saved entries " + IntToString(ArraySize(this.m_ids)));
  }
}

// ---- The game's hardcoded slot lists learn about the six slots (guns: the gun set; melee: the melee set, 1.7.4).

@wrapMethod(InventoryDataManagerV2)
public final static func GetAttachmentSlotsForInventory() -> array<TweakDBID> {
  let slots: array<TweakDBID> = wrappedMethod();
  let n: Int32 = 1;
  while n <= SCPExtras.MaxSlots() {
    ArrayPush(slots, SCPExtras.ExtraSlotAt(n));
    ArrayPush(slots, SCPExtras.ExtraMeleeSlotAt(n));
    n += 1;
  }
  return slots;
}

@wrapMethod(UIInventoryItemModsStaticData)
public final static func GetAttachmentSlots(itemType: gamedataItemType) -> array<TweakDBID> {
  let slots: array<TweakDBID> = wrappedMethod(itemType);
  let n: Int32 = 1;
  if SCPExtras.IsRangedType(itemType) {
    while n <= SCPExtras.MaxSlots() {
      ArrayPush(slots, SCPExtras.ExtraSlotAt(n));
      n += 1;
    }
  } else {
    if SCPExtras.IsMeleeType(itemType) {
      while n <= SCPExtras.MaxSlots() {
        ArrayPush(slots, SCPExtras.ExtraMeleeSlotAt(n));
        n += 1;
      }
    }
  }
  return slots;
}

// Also the mod screen's "may this mod go in that slot" check (inventoryItemMode.swift) and what comes back off a
// dismantled gun (RPGManager.GetRetrievableAttachments).
@wrapMethod(RPGManager)
public final static func GetModsSlotIDs(type: gamedataItemType) -> array<TweakDBID> {
  let slots: array<TweakDBID> = wrappedMethod(type);
  let n: Int32 = 1;
  if SCPExtras.IsRangedType(type) {
    while n <= SCPExtras.MaxSlots() {
      ArrayPush(slots, SCPExtras.ExtraSlotAt(n));
      n += 1;
    }
  } else {
    if SCPExtras.IsMeleeType(type) {
      while n <= SCPExtras.MaxSlots() {
        ArrayPush(slots, SCPExtras.ExtraMeleeSlotAt(n));
        n += 1;
      }
    }
  }
  return slots;
}

// ---- Each gun shows only the extra slots it was given.

@wrapMethod(InventoryDataManagerV2)
private final func ShouldSlotBeAvailable(itemData: wref<gameItemData>, attachmentSlotRecord: wref<AttachmentSlot_Record>, owner: wref<GameObject>, itemId: ItemID) -> Bool {
  if IsDefined(attachmentSlotRecord) && SCPExtras.ExtraIndex(attachmentSlotRecord.GetID()) > 0 {
    return SCPExtras.SlotShown(owner, itemId, attachmentSlotRecord.GetID());
  }
  return wrappedMethod(itemData, attachmentSlotRecord, owner, itemId);
}

@wrapMethod(InventoryDataManagerV2)
public final func GetAttachements(owner: wref<GameObject>, itemData: wref<gameItemData>, usedSlots: array<TweakDBID>, emptySlots: array<TweakDBID>, mods: script_ref<array<ref<MinimalItemTooltipModData>>>, dedicatedMods: script_ref<array<ref<MinimalItemTooltipModAttachmentData>>>) -> Void {
  if IsDefined(itemData) && (SCPExtras.HasAnyExtra(usedSlots) || SCPExtras.HasAnyExtra(emptySlots)) {
    let used: array<TweakDBID> = SCPExtras.FilterSlots(owner, itemData.GetID(), usedSlots);
    let empty: array<TweakDBID> = SCPExtras.FilterSlots(owner, itemData.GetID(), emptySlots);
    wrappedMethod(owner, itemData, used, empty, mods, dedicatedMods);
    return;
  }
  wrappedMethod(owner, itemData, usedSlots, emptySlots, mods, dedicatedMods);
}

// The newer inventory item (tooltip, tile dots): its empty/used lists are filtered before they are used.
@wrapMethod(UIInventoryItemModsManager)
private final func GetAttachements(owner: wref<GameObject>, inventoryItem: wref<UIInventoryItem>) -> Void {
  if IsDefined(inventoryItem) && (SCPExtras.HasAnyExtra(this.m_emptySlots) || SCPExtras.HasAnyExtra(this.m_usedSlots)) {
    this.m_emptySlots = SCPExtras.FilterSlots(owner, inventoryItem.GetID(), this.m_emptySlots);
    this.m_usedSlots = SCPExtras.FilterSlots(owner, inventoryItem.GetID(), this.m_usedSlots);
  }
  wrappedMethod(owner, inventoryItem);
}

// ---- An extra slot offers the mods that fit the gun's own first mod slot.
//
// SLOW EQUIP (Gary, test20 3 Oct: 0.5-1.1 s frames on clicking a weapon slot / picking a gun, only on guns with
// added slots). Until test20 the game was asked for the parts of every slot INCLUDING our six. Every ranged mod of
// every class lists our slots (SCPExtrasTweak), so for each of them the game's GetPlayerPartsInventoryData built the
// item data of every gun mod in the backpack, then de-duplicated across slots (PlacementSlotsContains per item per
// earlier slot) - and we threw most of it away afterwards. Now the question is asked the cheap way: our slots are
// swapped for the gun's own first mod slot (what PartFits kept anyway), so the game works through the same mods as
// on a gun without added slots.
// Empty result = leave the question as it was (no added slot asked for, or the gun is unknown).
@addMethod(InventoryDataManagerV2)
private final func SCPNarrowSlots(item: ItemID, slots: array<TweakDBID>) -> array<TweakDBID> {
  let narrowed: array<TweakDBID>;
  let group: TweakDBID;
  let gun: ItemID;
  let ownOnly: Bool;
  if !SCPExtras.HasAnyExtra(slots) {
    return narrowed;
  }
  gun = SCPExtras.GunFor(item);
  group = SCPExtras.GroupSlotFor(gun);
  if !TDBID.IsValid(group) {
    return narrowed;   // gun unknown: offer every mod the slot takes rather than none
  }
  // test21: the weapon screen lists our (hidden) slots for EVERY ranged gun, so a gun without added slots
  // (Gary's Sovereign: 0) asked for the group slot's mods too. Such a gun now asks exactly what vanilla asks.
  // A single slot asked for is the one the player clicked (one of ours) - always answered.
  ownOnly = ArraySize(slots) > 1 && SCPExtras.VisibleExtras(this.m_Player, gun) == 0;
  for s in slots {
    if SCPExtras.ExtraIndex(s) == 0 && !ArrayContains(narrowed, s) {
      ArrayPush(narrowed, s);
    }
  }
  if !ownOnly && !ArrayContains(narrowed, group) {
    ArrayPush(narrowed, group);
  }
  if ArraySize(narrowed) == 0 {
    ArrayPush(narrowed, group);   // never hand the game an empty list in place of a real one
  }
  return narrowed;
}

// Patch 2.5 added "filteredItems" (array<ItemModParams>, opt) before outputItems - measured from the 2.5
// final.redscripts (22 Oct). The 2.31 three-argument wrap no longer matches and would stop every script mod
// compiling, so this now has the 2.5 shape and passes the new list straight through.
@wrapMethod(InventoryDataManagerV2)
public final func GetPlayerInventoryPartsForItemRef(item: ItemID, const slotIDs: script_ref<array<TweakDBID>>, opt filteredItems: array<ItemModParams>, outputItems: script_ref<array<InventoryItemData>>) -> Void {
  let slots: array<TweakDBID> = Deref(slotIDs);
  let narrowed: array<TweakDBID> = this.SCPNarrowSlots(item, slots);
  if ArraySize(narrowed) > 0 {
    wrappedMethod(item, narrowed, filteredItems, outputItems);
    return;
  }
  wrappedMethod(item, slotIDs, filteredItems, outputItems);
}

@wrapMethod(InventoryDataManagerV2)
public final func GetPlayerInventoryPartsDataForItem(item: ItemID, const slotIDs: script_ref<array<TweakDBID>>) -> array<wref<gameItemData>> {
  let slots: array<TweakDBID> = Deref(slotIDs);
  let narrowed: array<TweakDBID> = this.SCPNarrowSlots(item, slots);
  if ArraySize(narrowed) > 0 {
    return wrappedMethod(item, narrowed);
  }
  return wrappedMethod(item, slotIDs);
}

// ---- Names and empty-slot pictures: our slots look like an ordinary mod slot.

@wrapMethod(UIItemsHelper)
public final static func GetEmptySlotName(slotId: TweakDBID) -> String {
  if SCPExtras.IsMeleeSlot(slotId) {
    return wrappedMethod(t"AttachmentSlots.Blade_WeaponMod1");   // "Empty Melee Mod Slot"
  }
  if SCPExtras.ExtraIndex(slotId) > 0 {
    return wrappedMethod(t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1");
  }
  return wrappedMethod(slotId);
}

@wrapMethod(UIItemsHelper)
public final static func GetSlotName(slotID: TweakDBID, itemType: gamedataItemType, equipmentArea: gamedataEquipmentArea) -> String {
  if SCPExtras.IsMeleeSlot(slotID) {
    return wrappedMethod(t"AttachmentSlots.Blade_WeaponMod1", itemType, equipmentArea);
  }
  if SCPExtras.ExtraIndex(slotID) > 0 {
    return wrappedMethod(t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1", itemType, equipmentArea);
  }
  return wrappedMethod(slotID, itemType, equipmentArea);
}

@wrapMethod(UIItemsHelper)
public final static func GetSlotShadowIcon(slotID: TweakDBID, itemType: gamedataItemType, equipmentArea: gamedataEquipmentArea) -> CName {
  if SCPExtras.IsMeleeSlot(slotID) {
    return wrappedMethod(t"AttachmentSlots.Blade_WeaponMod1", itemType, equipmentArea);
  }
  if SCPExtras.ExtraIndex(slotID) > 0 {
    return wrappedMethod(t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1", itemType, equipmentArea);
  }
  return wrappedMethod(slotID, itemType, equipmentArea);
}

@wrapMethod(UIItemsHelper)
public final static func GetLootingShadowIcon(slotID: TweakDBID, itemType: gamedataItemType, equipmentArea: gamedataEquipmentArea) -> CName {
  if SCPExtras.IsMeleeSlot(slotID) {
    return wrappedMethod(t"AttachmentSlots.Blade_WeaponMod1", itemType, equipmentArea);
  }
  if SCPExtras.ExtraIndex(slotID) > 0 {
    return wrappedMethod(t"AttachmentSlots.Power_AR_SMG_LMG_WeaponMod1", itemType, equipmentArea);
  }
  return wrappedMethod(slotID, itemType, equipmentArea);
}

// ---- A workbench upgrade can open the gun's second slot: keep it at 6 in total.

@wrapMethod(CraftingSystem)
private final func UpgradeItem(owner: wref<GameObject>, itemID: ItemID) -> Void {
  let system: ref<SCPExtrasSystem>;
  wrappedMethod(owner, itemID);
  if IsDefined(owner) {
    system = SCPExtrasSystem.Get(owner.GetGame());
    if IsDefined(system) {
      system.SyncIconicTier(owner, itemID);   // CaptainXavy's bug: tier frozen after a skin change
      system.Trim(owner, itemID);
      if system.IsTierTracked(itemID) {
        system.NoteTier(owner, itemID);       // tier guard: the upgraded tier is the one to keep now
      }
    }
  }
}

// ---- TIER GUARD triggers (1.7.10-test7, Nexus bug 1184944; see SCPExtrasSystem.m_tierGun) ----

public class SCPTierGuardCallback extends DelayCallback {
  public let system: wref<SCPExtrasSystem>;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.GuardAfterLoad();
    }
  }
}

// 1.7.10-test8: the check 1 s after a skin change (SCPExtrasSystem.GuardSoon)
public class SCPTierGuardItemCallback extends DelayCallback {
  public let system: wref<SCPExtrasSystem>;
  public let gun: ItemID;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.GuardOneNow(this.gun, "after swap");
    }
  }
}

// Every opening of a stash or a car trunk runs the game's stash fixers first (ScaleStashIconicsToPlayerLevel knocks a
// re-skinned StashScaling_Iconic gun down to Tier 1). Our guns in it are checked right after, before the screen shows.
@wrapMethod(Stash)
public final static func ProcessStashRetroFixes(stashObj: ref<GameObject>) -> Void {
  let system: ref<SCPExtrasSystem>;
  wrappedMethod(stashObj);
  if IsDefined(stashObj) {
    system = SCPExtrasSystem.Get(stashObj.GetGame());
    if IsDefined(system) {
      system.GuardAll(stashObj, "stash");
    }
  }
}

// A gun coming into V's backpack (from a stash, or the new gun of a skin change) gets the game's pick-up fixers
// (SetIconicWeaponsTier, TryScaleItemToPlayer); a gun of ours is checked right after them.
@wrapMethod(PlayerPuppet)
protected cb func OnItemAddedToInventory(evt: ref<ItemAddedEvent>) -> Bool {
  let result: Bool = wrappedMethod(evt);
  let system: ref<SCPExtrasSystem>;
  if IsDefined(evt) && ItemID.IsValid(evt.itemID) {
    system = SCPExtrasSystem.Get(this.GetGame());
    if IsDefined(system) && system.IsTierTracked(evt.itemID) {
      system.TierGuard(this, evt.itemID, "picked up");
    }
  }
  return result;
}

// ---- Workbench upgrade PREVIEW of a re-skinned iconic (Nexus bug 1160251, rjsxoddl8tp, 1.7.0).
// The game draws the "after" stats by adding 1 to WasItemUpgraded for a moment (UpgradingScreenController.
// ApplyQualityModifier(1.0)), reading the stats, then taking it back (-1.0). On an untouched iconic the record's
// curve turns that count into Quality, so the bars move. A skin change pins Quality as a saved number (see
// SyncIconicTier), so the count moves but Quality does not: the preview showed no change, although the real
// upgrade does raise the tier (our CraftingSystem.UpgradeItem wrap -> SyncIconicTier). So for the preview only:
// when Quality x 2 + IsItemPlus does not follow the raised count, set them from it the way SyncIconicTier will,
// and put the exact old values back on the -1 call. Guns whose tier already follows the count are not touched.
@addField(UpgradingScreenController)
private let scpPreviewPinned: Bool;

@addField(UpgradingScreenController)
private let scpPreviewQuality: Float;

@addField(UpgradingScreenController)
private let scpPreviewPlus: Float;

@wrapMethod(UpgradingScreenController)
private func ApplyQualityModifier(multiplier: Float) -> Void {
  let itemData: wref<gameItemData>;
  let ss: ref<StatsSystem>;
  let system: ref<SCPExtrasSystem>;
  let sid: StatsObjectID;
  let count: Int32;
  let q: Int32;
  let p: Int32;
  wrappedMethod(multiplier);
  itemData = InventoryItemData.GetGameItemData(this.m_selectedItemData);
  system = SCPExtrasSystem.Get(this.m_Game);
  if !IsDefined(itemData) || !IsDefined(system) {
    return;
  }
  ss = GameInstance.GetStatsSystem(this.m_Game);
  sid = itemData.GetStatsObjectID();
  if multiplier < 0.0 {
    if this.scpPreviewPinned {
      system.PreviewPin(ss, sid, gamedataStatType.Quality, this.scpPreviewQuality);
      system.PreviewPin(ss, sid, gamedataStatType.IsItemPlus, this.scpPreviewPlus);
      this.scpPreviewPinned = false;
    }
    return;
  }
  this.scpPreviewPinned = false;
  if !RPGManager.IsItemIconic(itemData) {
    return;
  }
  count = Min(10, Max(0, RoundF(ss.GetStatValue(sid, gamedataStatType.WasItemUpgraded))));
  q = RoundF(ss.GetStatValue(sid, gamedataStatType.Quality));
  p = RoundF(ss.GetStatValue(sid, gamedataStatType.IsItemPlus));
  if q * 2 + p == count {
    return;
  }
  this.scpPreviewQuality = ss.GetStatValue(sid, gamedataStatType.Quality);
  this.scpPreviewPlus = ss.GetStatValue(sid, gamedataStatType.IsItemPlus);
  this.scpPreviewPinned = true;
  q = Min(4, count / 2);
  system.PreviewPin(ss, sid, gamedataStatType.Quality, Cast<Float>(q));
  system.PreviewPin(ss, sid, gamedataStatType.IsItemPlus, Cast<Float>(count - q * 2));
}

// ---- The weapon screen's MODS column (Gary, test4/test5: 6 slots in one column run off the bottom of the screen).
// The column is the chooser's m_slotsContainer - an inkUniformGridWidget (test5 log). With more than 4 mod slots
// it wraps after 2 from 4 slots up, so the mods sit two to a row (Gary); 3 or fewer stay as the game draws them.
// The game's own wrapping count is remembered the first time and put back.
@addField(InventoryGenericItemChooser)
private let scpModGridWrap: Uint32;

// test7: the game's own wrapping count is 0, which the old "== 0 means not read yet" test took as unset - it then
// read back OUR 2 as the game's, so a gun taken back to 2 slots kept them side by side (Gary, 2 Oct).
@addField(InventoryGenericItemChooser)
private let scpModGridWrapKnown: Bool;

@wrapMethod(InventoryGenericItemChooser)
protected func RebuildSlots() -> Void {
  wrappedMethod();
  this.SCPFitModColumn();
}

@addMethod(InventoryGenericItemChooser)
private final func SCPFitModColumn() -> Void {
  let grid: wref<inkUniformGrid> = inkCompoundRef.Get(this.m_slotsContainer) as inkUniformGrid;
  let n: Int32 = inkCompoundRef.GetNumChildren(this.m_slotsContainer);
  let wrap: Uint32;
  if !IsDefined(grid) {
    return;
  }
  if !this.scpModGridWrapKnown {
    this.scpModGridWrap = grid.GetWrappingWidgetCount();
    this.scpModGridWrapKnown = true;
  }
  if n >= 4 {      // Gary (test8): two columns from 4 slots, not 5
    // horizontal: wrapping count = widgets per row; vertical: widgets per column
    wrap = Equals(grid.GetOrientation(), inkEOrientation.Horizontal) ? 2u : Cast<Uint32>((n + 1) / 2);
  } else {
    wrap = this.scpModGridWrap;
  }
  if wrap != grid.GetWrappingWidgetCount() {
    grid.SetWrappingWidgetCount(wrap);
    SCPExtras.Log("mods column: " + IntToString(n) + " slots, orientation " + ToString(grid.GetOrientation())
      + ", game's wrap " + ToString(this.scpModGridWrap) + " -> " + ToString(wrap));
  }
}

// ---- The weapon TILE's mod dots (1.6.6-test7, Gary 26 Oct): with our added slots a gun has up to 8 dots, and the
// tile's dot grid (InventoryItemDisplayController.m_commonModsRoot) wraps them two to a row, so they run down the
// tile's left side over 2.5's dual-wield icon. With more than 4 dots they now sit four to a row (4 x 2); 4 or fewer
// stay as the game draws them. Only acts when the dot holder is a uniform grid; the game's own wrap is put back.
@addField(InventoryItemDisplayController)
private let scpDotWrap: Uint32;

@addField(InventoryItemDisplayController)
private let scpDotWrapKnown: Bool;

@wrapMethod(InventoryItemDisplayController)
protected func NewUpdateMods(itemData: wref<UIInventoryItem>) -> Void {
  wrappedMethod(itemData);
  this.SCPFitModDots();
}

@wrapMethod(InventoryItemDisplayController)
protected func UpdateMods() -> Void {
  wrappedMethod();
  this.SCPFitModDots();
}

@addMethod(InventoryItemDisplayController)
private final func SCPFitModDots() -> Void {
  let holder: wref<inkCompoundWidget> = inkCompoundRef.Get(this.m_commonModsRoot) as inkCompoundWidget;
  let grid: wref<inkUniformGrid> = holder as inkUniformGrid;
  let n: Int32;
  let wrap: Uint32;
  if !IsDefined(grid) {
    if IsDefined(holder) && !this.scpDotWrapKnown && holder.GetNumChildren() > 4 {
      this.scpDotWrapKnown = true;     // log once per tile: what the dot holder really is (test8 diagnostics)
      SCPExtras.Log("mod dots: holder is " + NameToString(holder.GetClassName()) + ", "
        + IntToString(holder.GetNumChildren()) + " children - not a uniform grid, left as drawn");
    }
    return;
  }
  n = grid.GetNumChildren();
  if !this.scpDotWrapKnown {
    this.scpDotWrap = grid.GetWrappingWidgetCount();
    this.scpDotWrapKnown = true;
  }
  if n > 4 {
    // horizontal: wrapping count = dots per row (4 across); vertical: dots per column (2 high, so 4 across)
    wrap = Equals(grid.GetOrientation(), inkEOrientation.Horizontal) ? 4u : 2u;
  } else {
    wrap = this.scpDotWrap;
  }
  if wrap != grid.GetWrappingWidgetCount() {
    grid.SetWrappingWidgetCount(wrap);
  }
}

// ---- The weapon hover card (Gary, test13: a gun with 6 mods + 2 attachments makes the card run off the bottom of
// the screen). The game draws its UI on a 3840 x 2160 canvas scaled to any screen, so this is about the card's
// LENGTH, not the screen size. After the card is laid out (its sections are spawned a moment later, so it is
// measured twice), a card taller than the screen is drawn smaller - from its top edge - just enough to fit. A card
// that fits is left exactly as the game draws it.
// test15: no "hover card" line at all, though the cards were fine - the inventory fills its card through
// SetData -> NEW_UpdateLayout (private), not UpdateLayout, and test14's see-through proved the old hook ran for SOME
// card. test16 hooks SetData as well, on both card classes the game has, and logs every stage (capped per card) so
// one hover shows which path runs, whether the timer fires and what the sizes are.
public class SCPCardFitter extends IScriptable {
  private let m_root: wref<inkWidget>;
  private let m_proxy: ref<inkAnimProxy>;
  private let m_checks: Int32;
  private let m_who: String;
  private let m_parts: Int32;
  private let m_gun: String;
  private let m_scale: Float;
  private let m_texts: array<wref<inkText>>;   // the texts made smaller on this card, and their own sizes
  private let m_sizes: array<Int32>;
  private let m_backpack: Bool;                // 1.7.10-test4: this card shows in the Backpack (smaller card area)

  // test18: the text estimate came out ~4x too small (350-620 for every card), so the size is decided by what makes
  // a card long: its mods + attachments, counted on the item itself. Gary's Psalm (6 mods + 2 attachments) ran a
  // little past the bottom; 6 or fewer always fit. 4% smaller per part over 6, never below 75%.
  public func SetItem(id: ItemID) -> Void {
    let player: ref<PlayerPuppet> = GetPlayer(GetGameInstance());
    let slots: array<TweakDBID>;
    let name: String;
    this.m_parts = 0;
    this.m_gun = ItemID.IsValid(id) ? TDBID.ToStringDEBUG(ItemID.GetTDBID(id)) : "?";
    if !IsDefined(player) || !ItemID.IsValid(id) || !IsDefined(TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(id))) {
      return;
    }
    GameInstance.GetTransactionSystem(GetGameInstance()).GetUsedSlotsOnItem(player, id, slots);
    for s in slots {
      name = TDBID.ToStringDEBUG(s);
      if StrContains(name, "WeaponMod") || StrContains(name, "SCP_ExtraMod") || StrContains(name, "Scope")
          || StrContains(name, "PowerModule") {
        this.m_parts += 1;
      }
    }
    // test32 (Gary: Psalm with 3 mods + 3 EMPTY mod slots, and the Buzzsaw, were full size and cut off): the card shows
    // a line for every EMPTY slot too ("Empty Mod Slot", "Empty Scope Slot"...), so those count as well - the same
    // slots the card lists: scope + muzzle, the gun's own mod slots that are open, and the added slots it shows.
    let empty: array<TweakDBID>;
    let itemData: wref<gameItemData> = GameInstance.GetTransactionSystem(GetGameInstance()).GetItemData(player, id);
    let rec: wref<AttachmentSlot_Record>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetEmptySlotsOnItem(player, id, empty);
    for e in empty {
      if SCPExtras.ExtraIndex(e) > 0 {
        if SCPExtras.SlotShown(player, id, e) {
          this.m_parts += 1;
        }
      } else {
        name = TDBID.ToStringDEBUG(e);
        if StrContains(name, "Scope") || StrContains(name, "PowerModule") {
          this.m_parts += 1;
        } else {
          if StrContains(name, "WeaponMod") && !StrContains(name, "Iconic") && IsDefined(itemData) {
            rec = TweakDBInterface.GetAttachmentSlotRecord(e);
            if IsDefined(rec) && (RPGManager.IsSlotAvailable(itemData, rec) || RPGManager.ShouldSlotBeAvailable(player, id, rec)) {
              this.m_parts += 1;
            }
          }
        }
      }
    }
  }

  // before the game fills the card for another item: stop the timer and put every text we shrank back to its own
  // size (the game reuses card widgets from hover to hover - a plain card must never inherit a small font)
  public func Reset(root: wref<inkWidget>) -> Void {
    let proxy: ref<inkAnimProxy> = this.m_proxy;
    SCPCards.Remove(this);
    // 1.7.10: forget the timer first, so a check that still fires from a stopped timer finds nothing to do (OnTimer)
    this.m_proxy = null;
    if IsDefined(proxy) {
      proxy.Stop();
    }
    this.RestoreTexts();
    this.m_scale = 1.0;
    SCPCards.Sweep();
    if IsDefined(root) {
      root.SetScale(new Vector2(1.0, 1.0));   // 1.5.0 test builds scaled the whole card - never again, but undo it
    }
  }

  // every text this card made smaller goes back to its first own size (SCPCards.BaseSize) - always the same size,
  // never one learned from what the text shows now
  private func RestoreTexts() -> Void {
    let i: Int32 = 0;
    let base: Int32;
    while i < ArraySize(this.m_texts) {
      if IsDefined(this.m_texts[i]) {
        base = SCPCards.BaseSize(this.m_texts[i], this.m_sizes[i]);
        if this.m_texts[i].GetFontSize() != base {
          this.m_texts[i].SetFontSize(base);
        }
        SCPCards.Restored(this.m_texts[i]);
      }
      i += 1;
    }
    ArrayClear(this.m_texts);
    ArrayClear(this.m_sizes);
  }

  // 1.7.10-test4 (Gary: in the Backpack a full Malorian's card - alone and side by side - had its bottom row, price /
  // weight / ammo, cut off; the main Inventory fits). Measured in the game files: the Backpack's card area is SHORTER.
  // backpack.inkwidget's gameuiTooltipsManager keeps cards 205 units below the screen top (screenMargin top 205,
  // bottom 125 = 1830 of 2160 units), the Inventory and vendor screens use top 0 (2035 units). Cards can't go higher
  // there (the game keeps that strip for the Backpack's header), so a big card's text shrinks a little more there:
  // 205 units is about 1.75 parts' worth (each part over 6 takes 8%), so 14% more - still never below 70%.
  // Cards of 6 parts or fewer stay exactly as the game draws them, on every screen.
  public func SetScreen(backpack: Bool) -> Void {
    this.m_backpack = backpack;
  }

  public func Begin(who: String, root: wref<inkWidget>, inner: wref<inkWidget>, back: wref<inkWidget>, path: String) -> Void {
    this.m_who = who;
    this.m_root = root;
    this.m_checks = 0;
    this.m_scale = 1.0;
    if this.m_parts > 6 {
      this.m_scale = 1.0 - 0.08 * Cast<Float>(this.m_parts - 6);
      if this.m_backpack {
        this.m_scale -= 0.14;
      }
      this.m_scale = MaxF(0.7, this.m_scale);
    }
    if this.m_scale >= 0.999 || !IsDefined(root) {
      // 1.7.10: a card that needs no shrinking keeps nothing small from an earlier pass of the same fill
      if ArraySize(this.m_texts) > 0 {
        SCPCards.Remove(this);
        this.RestoreTexts();
      }
      // 1.7.10-test4: a plain gun card in the Backpack is only measured (one log line, capped) - nothing changes on it
      if this.m_backpack && this.m_parts > 0 && IsDefined(root) && SCPCards.MaySizeLog() {
        this.m_checks = 2;
        this.Soon(0.45);
      }
      return;
    }
    // test27 (Gary: "impossible to read"): the game's SetData runs UpdateLayout INSIDE itself, and both are wrapped,
    // so the card was shrunk twice - the second pass stored the already-small sizes as the card's own and shrank them
    // again, and Reset later "restored" the small sizes onto the next, plain card. Shrink a card once: if this card's
    // texts are already recorded, only put the target sizes back.
    SCPCards.Add(this);     // so the mod lines this card builds later can find it (SCPCards.Adopt)
    this.Shrink(root, 0);   // texts already recorded are skipped - see Shrink
    this.Reapply();
    this.Soon(0.05);        // and again over the next half second - see OnTimer
  }

  // test30 (Gary: still at the top on the FIRST hover): a new card builds its sections (header, stats, mods...) in
  // the background and they arrive a frame or two after SetData; when the big mods section lands the game moves the
  // cards up to fit it and never moves them back. So each section's text is made smaller the moment it arrives, in
  // the same callback, before the game sees it at full size. Later hovers reuse the sections, so SetData covers them.
  public func AfterModule(module: wref<inkWidget>) -> Void {
    // 1.7.9: m_scale is 0 until the card's first Begin - the game builds a card's sections when the screen opens
    // (PrespawnLazyModules), before any item is shown, and those sections were drawn at 10 px
    if this.m_scale > 0.01 && this.m_scale < 0.999 && IsDefined(module) {
      this.Shrink(module, 0);
    }
  }

  public func Owns(w: wref<inkWidget>) -> Bool {
    return IsDefined(this.m_root) && w == this.m_root;
  }

  private func Reapply() -> Void {
    let i: Int32 = 0;
    while i < ArraySize(this.m_texts) {
      if IsDefined(this.m_texts[i]) {
        this.SetSmall(this.m_texts[i], this.m_sizes[i]);
      }
      i += 1;
    }
  }

  // the one place a text is made smaller: always from its OWN size (never from what it shows now), never below 70%
  private func SetSmall(text: wref<inkText>, own: Int32) -> Void {
    let scale: Float = ClampF(this.m_scale, 0.7, 1.0);
    let target: Int32 = Max(10, RoundF(Cast<Float>(own) * scale));
    if target > own {
      target = own;
    }
    if text.GetFontSize() != target {
      text.SetFontSize(target);
    }
    SCPCards.Shrunk(text, own, target);
  }

  // FINAL WAY (1.5.0, Gary 3 Oct): a card with 7+ mods + attachments gets SMALLER TEXT (8% per part over 6, never
  // below 70%). test14-test26 shrank the drawing (SetScale) instead - but the game places the cards from their
  // LAYOUT size, so it still pushed a full Psalm card (and the card beside it) up to the top of the screen with the
  // "EQUIPPED" bar cut off, whatever pivot we used. Smaller text makes the card really shorter: the game then places
  // it like any other card, next to the gun and next to the card it is compared with.
  private func Shrink(w: wref<inkWidget>, depth: Int32) -> Void {
    let text: wref<inkText>;
    let compound: wref<inkCompoundWidget>;
    let size: Int32;
    let i: Int32 = 0;
    let n: Int32;
    if !IsDefined(w) || depth > 14 || ArraySize(this.m_texts) >= 400 {
      return;
    }
    text = w as inkText;
    if IsDefined(text) {
      size = text.GetFontSize();
      if size > 0 && !this.IsRecorded(text) {
        // 1.7.9 (VenomNhelv: the cards' text got smaller with every hover, below 70%): the size a text has NOW may
        // already be one WE made smaller (another card's fitter, a module that arrived before the first card, a pass
        // that was cut short) - taking it as the text's own size made every hover shrink it again. SCPCards keeps
        // each text's real size; a text we already shrank keeps that size as its own.
        size = SCPCards.OwnSize(text, size);
        ArrayPush(this.m_texts, text);
        ArrayPush(this.m_sizes, size);
        this.SetSmall(text, size);
      }
      return;
    }
    compound = w as inkCompoundWidget;
    if IsDefined(compound) {
      n = compound.GetNumChildren();
      while i < n {
        this.Shrink(compound.GetWidgetByIndex(i), depth + 1);
        i += 1;
      }
    }
  }

  // An animation that changes nothing, used as a timer: ink animations run while the menu pauses the game. It holds
  // the card's scale at 1. test14 held the opacity, which froze the game's own fade-in half way (see-through cards).
  private func Soon(delay: Float) -> Void {
    let def: ref<inkAnimDef> = new inkAnimDef();
    let wait: ref<inkAnimScale> = new inkAnimScale();
    if !IsDefined(this.m_root) {
      return;
    }
    wait.SetStartScale(new Vector2(1.0, 1.0));
    wait.SetEndScale(new Vector2(1.0, 1.0));
    wait.SetDuration(delay);
    def.AddInterpolator(wait);
    if IsDefined(this.m_proxy) {
      this.m_proxy.Stop();
    }
    this.m_proxy = this.m_root.PlayAnimation(def);
    if IsDefined(this.m_proxy) {
      this.m_proxy.RegisterToCallback(inkanimEventType.OnFinish, this, n"OnTimer");
    }
  }

  // after the game's layout pass: any text a style put back to full size is made small again
  // test28 (Gary): the FIRST time a big card shows, it came up full size; hovering it again was right. The game fills
  // parts of a new card (the mod lines) a moment after SetData, so they were not there to be made smaller. Over the
  // first half second the card is walked again and any text that appeared since is made smaller too.
  // A safety net after the game's layout passes: any text that appeared or was put back to full size since is made
  // small (the real work happens as each piece is born - Begin, AfterModule, SCPCards.Adopt).
  protected cb func OnTimer(proxy: ref<inkAnimProxy>) -> Bool {
    // 1.7.10: only the card's current timer counts - one stopped by Reset, or left from an earlier card, does nothing
    if !IsDefined(this.m_proxy) || proxy != this.m_proxy {
      return true;
    }
    this.m_checks += 1;
    if this.m_scale < 0.999 {
      if IsDefined(this.m_root) {
        this.Shrink(this.m_root, 0);
      }
      this.Reapply();
    }
    if this.m_checks == 1 {
      this.Soon(0.1);
    } else {
      if this.m_checks == 2 {
        this.Soon(0.3);
      } else {
        if this.m_checks == 3 && this.m_backpack {
          this.Measure();
        }
      }
    }
    return true;
  }

  // 1.7.10-test4 MEASURE (log only, changes nothing): the card's laid-out size as its parent reports it
  // (inkCompoundWidget.GetChildSize - vanilla's radial menu reads sizes this way; GetSize/GetDesiredSize said 0 in
  // 1.5.0-test16), and its parents' up to the screen, so one Backpack hover shows whether the card fits the 2160 units.
  private func Measure() -> Void {
    let w: wref<inkWidget> = this.m_root;
    let parent: wref<inkCompoundWidget>;
    let size: Vector2;
    let depth: Int32 = 0;
    let line: String;
    if !IsDefined(w) || !SCPCards.MaySizeLog() {
      return;
    }
    SCPCards.SizeLogged();
    line = "card size (backpack): " + this.m_gun + ", " + IntToString(this.m_parts) + " parts, text "
      + IntToString(RoundF(this.m_scale * 100.0)) + "% ->";
    while IsDefined(w) && depth < 6 {
      parent = w.GetParentWidget() as inkCompoundWidget;
      if !IsDefined(parent) {
        break;
      }
      size = parent.GetChildSize(w);
      line += " " + NameToString(w.GetName()) + " " + IntToString(RoundF(size.X)) + "x" + IntToString(RoundF(size.Y))
        + " @" + IntToString(RoundF(w.GetTranslation().Y));
      w = parent;
      depth += 1;
    }
    SCPExtras.Log(line);
  }

  private func IsRecorded(text: wref<inkText>) -> Bool {
    let i: Int32 = 0;
    while i < ArraySize(this.m_texts) {
      if this.m_texts[i] == text {
        return true;
      }
      i += 1;
    }
    return false;
  }
}

// SMALL FROM BIRTH (test38, Gary 3 Oct). test27-37 made a big card's text smaller a moment AFTER the game built it,
// and on the FIRST hover the game had already placed the cards from the full size by then - nothing afterwards moved
// them down again (re-attach: ignored; showing them again like the comparison key: no change). The last piece built is
// the mod lines: each mod row (NewItemTooltipAttachmentGroupController) creates its lines in the background
// (OnEntrySpawned). Now each line is made small in that same callback - the card is never big, not even for a frame.
// The cards that are shrinking right now are listed here; a new line walks up to its card to find out.
public class SCPCards extends ScriptableService {
  private let m_active: array<wref<SCPCardFitter>>;
  // 1.7.9: every text a card fitter made smaller, with its own size and the size we gave it, shared by all cards.
  // A text that still shows the size we gave it is ours: its own size is the remembered one, never the small one.
  private let m_regTexts: array<wref<inkText>>;
  private let m_regOwn: array<Int32>;
  private let m_regSet: array<Int32>;
  private let m_foreign: Int32;      // 1.7.10: times a card text showed a size we did not give it (another mod)
  private let m_foreignLogged: Int32;
  private let m_sizeLogs: Int32;     // 1.7.10-test4: Backpack card size lines written this session (capped)

  public static func MaySizeLog() -> Bool {
    let cards: ref<SCPCards> = SCPCards.Get();
    return IsDefined(cards) && cards.m_sizeLogs < 30;
  }

  public static func SizeLogged() -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    if IsDefined(cards) {
      cards.m_sizeLogs += 1;
    }
  }

  private func Find(text: wref<inkText>) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_regTexts) {
      if this.m_regTexts[i] == text {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // the text's own size: the size it had the FIRST time any card fitter saw it - set once, never learned again.
  // 1.7.10 (VenomNhelv, main Inventory screen, with Inventory Adjustments Hub): 1.7.9 learned a new own size whenever
  // the text no longer showed the size we gave it. When something else changes the size after us (another mod that
  // scales card text from what it shows now), that changed - already small - size became the own size, every hover
  // shrank from it again and the text crept smaller and smaller. Our sizes now always come from the one size the
  // text had before we ever touched it, so whatever anyone else does, we give the same size every time.
  public static func OwnSize(text: wref<inkText>, now: Int32) -> Int32 {
    let cards: ref<SCPCards> = SCPCards.Get();
    let i: Int32;
    if !IsDefined(cards) || !IsDefined(text) {
      return now;
    }
    i = cards.Find(text);
    if i >= 0 {
      if cards.m_regSet[i] != now {
        cards.m_foreign += 1;        // someone else changed it after us - counted for the log (see Sweep)
      }
      return cards.m_regOwn[i];
    }
    return now;
  }

  public static func Shrunk(text: wref<inkText>, own: Int32, given: Int32) -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    let i: Int32;
    if !IsDefined(cards) || !IsDefined(text) {
      return;
    }
    i = cards.Find(text);
    if i < 0 {
      ArrayPush(cards.m_regTexts, text);
      ArrayPush(cards.m_regOwn, own);
      ArrayPush(cards.m_regSet, given);
    } else {
      cards.m_regSet[i] = given;     // 1.7.10: the own size stays the first one (see OwnSize)
    }
  }

  // 1.7.10: the size to put a text back to - its first own size (registered), else the one the card recorded
  public static func BaseSize(text: wref<inkText>, recorded: Int32) -> Int32 {
    let cards: ref<SCPCards> = SCPCards.Get();
    let i: Int32;
    if !IsDefined(cards) || !IsDefined(text) {
      return recorded;
    }
    i = cards.Find(text);
    if i >= 0 {
      if cards.m_regSet[i] != text.GetFontSize() {
        cards.m_foreign += 1;
      }
      return cards.m_regOwn[i];
    }
    return recorded;
  }

  // the text is back at its own size: what it shows now IS its own size
  public static func Restored(text: wref<inkText>) -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    let i: Int32;
    if !IsDefined(cards) || !IsDefined(text) {
      return;
    }
    i = cards.Find(text);
    if i >= 0 {
      cards.m_regSet[i] = cards.m_regOwn[i];
    }
  }

  // forget texts the game has thrown away (stat lines are rebuilt on every hover)
  public static func Sweep() -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    let i: Int32;
    if !IsDefined(cards) {
      return;
    }
    // 1.7.10: a few log lines (not one per hover) when another mod also changes card text sizes - evidence for reports
    if cards.m_foreign > 0 && (cards.m_foreignLogged == 0 || (cards.m_foreignLogged < 100 && cards.m_foreign >= 100)
        || (cards.m_foreignLogged < 1000 && cards.m_foreign >= 1000)) {
      cards.m_foreignLogged = cards.m_foreign;
      SCPExtras.Log("item card text: another mod changed a card text size after us (" + IntToString(cards.m_foreign)
        + " times this session) - our sizes stay based on each text's first size, so nothing shrinks over time");
    }
    i = ArraySize(cards.m_regTexts) - 1;
    while i >= 0 {
      if !IsDefined(cards.m_regTexts[i]) {
        ArrayErase(cards.m_regTexts, i);
        ArrayErase(cards.m_regOwn, i);
        ArrayErase(cards.m_regSet, i);
      }
      i -= 1;
    }
  }

  private static func Get() -> ref<SCPCards> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPCards") as SCPCards;
  }

  public static func Add(fitter: ref<SCPCardFitter>) -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    if IsDefined(cards) && !ArrayContains(cards.m_active, fitter) {
      ArrayPush(cards.m_active, fitter);
    }
  }

  public static func Remove(fitter: ref<SCPCardFitter>) -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    if IsDefined(cards) {
      ArrayRemove(cards.m_active, fitter);
    }
  }

  // a piece of a card was just built: if that card is a big one, make the piece small now
  public static func Adopt(piece: wref<inkWidget>) -> Void {
    let cards: ref<SCPCards> = SCPCards.Get();
    let w: wref<inkWidget> = piece;
    let depth: Int32 = 0;
    let i: Int32;
    if !IsDefined(cards) || ArraySize(cards.m_active) == 0 {
      return;
    }
    while IsDefined(w) && depth < 24 {
      i = 0;
      while i < ArraySize(cards.m_active) {
        if IsDefined(cards.m_active[i]) && cards.m_active[i].Owns(w) {
          cards.m_active[i].AfterModule(piece);
          return;
        }
        i += 1;
      }
      w = w.GetParentWidget();
      depth += 1;
    }
  }
}

@wrapMethod(NewItemTooltipAttachmentGroupController)
protected cb func OnEntrySpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  SCPCards.Adopt(widget);
  return result;
}

// the new item card (inventory, vendors, stash)
@addField(NewItemTooltipCommonController)
private let scpFitter: ref<SCPCardFitter>;

@addMethod(NewItemTooltipCommonController)
private final func SCPFitter() -> ref<SCPCardFitter> {
  if !IsDefined(this.scpFitter) {
    this.scpFitter = new SCPCardFitter();
  }
  return this.scpFitter;
}

@wrapMethod(NewItemTooltipCommonController)
public func SetData(tooltipData: ref<ATooltipData>) -> Void {
  let wrapper: ref<UIInventoryItemTooltipWrapper> = tooltipData as UIInventoryItemTooltipWrapper;
  let minimal: ref<MinimalItemTooltipData> = tooltipData as MinimalItemTooltipData;
  let none: ItemID;
  this.SCPFitter().Reset(this.GetRootWidget());
  // 1.7.10-test4: the Backpack's cards (alone and both sides of a comparison) come with the Backpack context
  this.SCPFitter().SetScreen(IsDefined(wrapper) && IsDefined(wrapper.m_displayContext)
    && Equals(wrapper.m_displayContext.GetDisplayContext(), ItemDisplayContext.Backpack));
  wrappedMethod(tooltipData);
  if IsDefined(wrapper) && IsDefined(wrapper.m_data) {
    this.SCPFitter().SetItem(wrapper.m_data.GetID());
  } else {
    // 1.7.10: the main Inventory screen sends InventoryTooltipData (neither a wrapper nor MinimalItemTooltipData);
    // the game turns it into m_data. 1.7.9 counted no gun there, so a big card shrank in the inner layout pass and
    // went back to full size a moment later - every hover there changed the card's text sizes twice.
    if IsDefined(minimal) {
      this.SCPFitter().SetItem(minimal.itemID);
    } else {
      this.SCPFitter().SetItem(IsDefined(this.m_data) ? this.m_data.itemID : none);
    }
  }
  this.SCPFitter().Begin("new", this.GetRootWidget(), inkWidgetRef.Get(this.m_root),
    inkWidgetRef.Get(this.m_backgroundContainer), "SetData");
}

@wrapMethod(NewItemTooltipCommonController)
protected func UpdateLayout() -> Void {
  this.SCPFitter().Reset(this.GetRootWidget());
  wrappedMethod();
  // A layout pass on its own (comparison switched on, Gary 3 Oct) has no item here in the inventory (its cards come
  // through SetData with a wrapper, m_data is empty) - keep the gun SetData counted, or the big card came back full size.
  if IsDefined(this.m_data) && ItemID.IsValid(this.m_data.itemID) {
    this.SCPFitter().SetItem(this.m_data.itemID);
  }
  this.SCPFitter().Begin("new", this.GetRootWidget(), inkWidgetRef.Get(this.m_root),
    inkWidgetRef.Get(this.m_backgroundContainer), "UpdateLayout");
}

// The new card's sections arrive in the background - see SCPCardFitter.AfterModule.
@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_EquippedModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_RecipeModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_HeaderModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_WeaponBarsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_DetailsStatsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_DescriptionModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_RequirementsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_DetailsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_BottomModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnNEW_BrokenModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnEquippedModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnRecipeModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnHeaderModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnWeaponBarsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnDetailsStatsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnDescriptionModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnRequirementsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnDetailsModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnBottomModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

@wrapMethod(NewItemTooltipCommonController)
protected cb func OnBrokenModuleSpawned(widget: ref<inkWidget>, userData: ref<IScriptable>) -> Bool {
  let result: Bool = wrappedMethod(widget, userData);
  this.SCPFitter().AfterModule(widget);
  return result;
}

// the older item card class (still in the game; logged to find out whether the inventory uses it)
@addField(ItemTooltipCommonController)
private let scpFitter: ref<SCPCardFitter>;

@addMethod(ItemTooltipCommonController)
private final func SCPFitter() -> ref<SCPCardFitter> {
  if !IsDefined(this.scpFitter) {
    this.scpFitter = new SCPCardFitter();
  }
  return this.scpFitter;
}

@wrapMethod(ItemTooltipCommonController)
public func SetData(tooltipData: ref<ATooltipData>) -> Void {
  let wrapper: ref<UIInventoryItemTooltipWrapper> = tooltipData as UIInventoryItemTooltipWrapper;
  let minimal: ref<MinimalItemTooltipData> = tooltipData as MinimalItemTooltipData;
  let none: ItemID;
  this.SCPFitter().Reset(this.GetRootWidget());
  // 1.7.10-test4: the Backpack's cards (alone and both sides of a comparison) come with the Backpack context
  this.SCPFitter().SetScreen(IsDefined(wrapper) && IsDefined(wrapper.m_displayContext)
    && Equals(wrapper.m_displayContext.GetDisplayContext(), ItemDisplayContext.Backpack));
  wrappedMethod(tooltipData);
  if IsDefined(wrapper) && IsDefined(wrapper.m_data) {
    this.SCPFitter().SetItem(wrapper.m_data.GetID());
  } else {
    // 1.7.10: the main Inventory screen sends InventoryTooltipData (neither a wrapper nor MinimalItemTooltipData);
    // the game turns it into m_data. 1.7.9 counted no gun there, so a big card shrank in the inner layout pass and
    // went back to full size a moment later - every hover there changed the card's text sizes twice.
    if IsDefined(minimal) {
      this.SCPFitter().SetItem(minimal.itemID);
    } else {
      this.SCPFitter().SetItem(IsDefined(this.m_data) ? this.m_data.itemID : none);
    }
  }
  this.SCPFitter().Begin("old", this.GetRootWidget(), inkWidgetRef.Get(this.m_root),
    inkWidgetRef.Get(this.m_backgroundContainer), "SetData");
}
