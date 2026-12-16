// Lets a re-skinned scope be fitted again after it has been taken off a gun.
//
// The gun's scope page (InventoryDataManagerV2.GetPlayerInventoryPartsForItemRef) only offers a
// scope whose RECORD is named in the gun's own list for AttachmentSlots.Scope - the weapon's
// slotPartList -> itemPartList -> item, e.g. Items.HandgunPossibleScopesList. Our
// Items.SCP_w_att_scope_<model>__<look> records were in none of those lists, so a re-skinned scope
// in the backpack was never offered (Nexus bug report, 29 Sep; Gary proved it in game, and a save +
// reload did not change it). Craft All Scope Variants adds its own scopes to the same lists.
//
// For every scope list in the game - vanilla, Phantom Liberty, or another mod's - that names one of
// the 16 scope models, this adds our looks of that model. So a look fits exactly the guns its model
// already fits, no more. Weight 0: the fitting check ignores weight, and 0 keeps our looks out of
// any random pick from these lists. A model whose record is missing (long_06 without Phantom
// Liberty) is skipped, so no list ever names a record that does not exist.
//
// Run TWICE since 1.5.1: at TweakDB time, and once more the first time the weapon screen opens (see
// SCPScopeFittingRuntime below), for any mod that widens scope lists at runtime. On Gary's setup (Unlocked
// Attachments CET) the second pass found nothing left to add (test2-4 reports, 3 Oct) - it is cheap insurance.
public class SCPScopeFitting extends ScriptableTweak {
  protected cb func OnApply() -> Void {
    SCPScopeFitting.AddLooks();
  }

  // Adds our looks to every scope list that names their model; returns how many lists it changed.
  public static func AddLooks() -> Int32 {
    let changed: Int32 = 0;
    let models: array<String>;
    let modelIds: array<TweakDBID>;
    let fitsLikeIds: array<TweakDBID>;
    let baseName: String;
    let i: Int32;
    let m: Int32;
    let listId: TweakDBID;
    let elements: array<TweakDBID>;
    let items: array<TweakDBID>;
    let added: array<TweakDBID>;
    let count: Int32;
    let look: String;
    let elementId: String;

    ArrayPush(models, "Items.w_att_scope_long_01");
    ArrayPush(models, "Items.w_att_scope_long_02");
    ArrayPush(models, "Items.w_att_scope_long_03");
    ArrayPush(models, "Items.w_att_scope_long_04");
    ArrayPush(models, "Items.w_att_scope_long_05");
    ArrayPush(models, "Items.w_att_scope_long_06");
    ArrayPush(models, "Items.w_att_scope_short_01");
    ArrayPush(models, "Items.w_att_scope_short_02");
    ArrayPush(models, "Items.w_att_scope_short_03");
    ArrayPush(models, "Items.w_att_scope_short_04");
    ArrayPush(models, "Items.w_att_scope_short_05");
    ArrayPush(models, "Items.w_att_scope_short_06");
    ArrayPush(models, "Items.w_att_scope_short_07");
    ArrayPush(models, "Items.w_att_scope_sniper_01");
    ArrayPush(models, "Items.w_att_scope_sniper_02");
    ArrayPush(models, "Items.w_att_scope_sniper_03");
    // Tier 5 records (1.5.1): their looks fit wherever the Tier 4 record OR the Tier 5 record is listed.
    ArrayPush(models, "Items.w_att_scope_long_04_legendary");
    ArrayPush(models, "Items.w_att_scope_long_05_legendary");
    ArrayPush(models, "Items.w_att_scope_short_06_legendary");
    ArrayPush(models, "Items.w_att_scope_short_07_legendary");
    ArrayPush(models, "Items.w_att_scope_sniper_01_legendary");
    ArrayPush(models, "Items.w_att_scope_sniper_03_legendary");
    m = 0;
    while m < ArraySize(models) {
      ArrayPush(modelIds, TDBID.Create(models[m]));
      // StrReplace rewrites the string it is handed (test3 report, 3 Oct: every "_legendary" model came out as
      // its Tier 4 name, so no Tier 5 look was ever added) - shorten a COPY, never models[m] itself.
      baseName = models[m];
      ArrayPush(fitsLikeIds, TDBID.Create(StrReplace(baseName, "_legendary", "")));
      m += 1;
    }

    // One list element per look of ours, shared by every list that takes its model.
    m = 0;
    while m < ArraySize(models) {
      if IsDefined(TweakDBInterface.GetRecord(modelIds[m])) {
        count = SCPScopeCatalogue.LookCountFor(models[m]);
        i = 0;
        while i < count {
          look = SCPScopeCatalogue.LookAt(models[m], i);
          if StrLen(look) > 0 {
            elementId = SCPScopeFitting.ElementIdFor(models[m], look);
            if TweakDBManager.CreateRecord(StringToName(elementId), n"gamedataItemPartListElement_Record") {
              TweakDBManager.SetFlat(StringToName(elementId + ".item"), ToVariant(TDBID.Create(SCPScopeCatalogue.PinnedIdFor(models[m], look))));
              TweakDBManager.SetFlat(StringToName(elementId + ".weight"), ToVariant(0.0));
              TweakDBManager.UpdateRecord(TDBID.Create(elementId));
            }
          }
          i += 1;
        }
      }
      m += 1;
    }

    for record in TweakDBInterface.GetRecords(n"gamedataSlotItemPartListElement_Record") {
      listId = record.GetID();
      if TweakDBInterface.GetForeignKeyDefault(listId + t".slot") == t"AttachmentSlots.Scope" {
        elements = TweakDBInterface.GetForeignKeyArray(listId + t".itemPartList");
        ArrayClear(items);
        i = 0;
        while i < ArraySize(elements) {
          ArrayPush(items, TweakDBInterface.GetForeignKeyDefault(elements[i] + t".item"));
          i += 1;
        }
        ArrayClear(added);
        m = 0;
        while m < ArraySize(models) {
          if (ArrayContains(items, modelIds[m]) || ArrayContains(items, fitsLikeIds[m])) && IsDefined(TweakDBInterface.GetRecord(modelIds[m])) {
            count = SCPScopeCatalogue.LookCountFor(models[m]);
            i = 0;
            while i < count {
              look = SCPScopeCatalogue.LookAt(models[m], i);
              if StrLen(look) > 0 && !ArrayContains(items, TDBID.Create(SCPScopeCatalogue.PinnedIdFor(models[m], look))) {
                ArrayPush(added, TDBID.Create(SCPScopeFitting.ElementIdFor(models[m], look)));
              }
              i += 1;
            }
          }
          m += 1;
        }
        if ArraySize(added) > 0 {
          i = 0;
          while i < ArraySize(added) {
            ArrayPush(elements, added[i]);
            i += 1;
          }
          TweakDBManager.SetFlat(listId + t".itemPartList", ToVariant(elements));
          TweakDBManager.UpdateRecord(listId);
          changed += 1;
        }
      }
    }
    return changed;
  }

  // Items.w_att_scope_short_04 + neon1 -> Items.SCPFit_w_att_scope_short_04__neon1
  public static func ElementIdFor(model: String, look: String) -> String {
    return "Items.SCPFit_" + StrReplace(model, "Items.", "") + "__" + look;
  }
}

// The second run (1.5.1): once per game launch, the first time the weapon screen opens - by then every
// CET mod (Unlocked Attachments' CET version included) has finished widening the lists.
public class SCPScopeFittingRuntime extends ScriptableService {
  private let m_done: Bool;

  public static func Get() -> ref<SCPScopeFittingRuntime> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPScopeFittingRuntime") as SCPScopeFittingRuntime;
  }

  public func RunOnce() -> Void {
    if this.m_done {
      return;
    }
    this.m_done = true;
    SCPScopeFitting.AddLooks();
  }
}
