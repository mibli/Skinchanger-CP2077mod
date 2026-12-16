// 1.7.5 (Give 'Em Guns support + the promised "skins for modded guns built on game guns", 5 Nov 2026).
//
// A modded gun - a weapon record another mod adds on a game gun's model (same appearanceResourceName), e.g. a
// "named" Ajax - used to be offered that model's looks as the GAME gun's look records (Items.SCP_Preset_Ajax_*):
// a skin change turned it into the game gun, losing its own name and stats. Now, at start-up, right after the
// iconic copies (SCPIconicCopies.Make calls Make() inside its batch), each such gun gets its OWN look records,
// cloned from the gun itself with the look's flats, exactly like the iconic copies:
//   Items.SCP_<modded record>__<look>   (plain gun - the picker and the uninstall code read it like any SCP_ look)
//   Items.SCPI_<modded record>__<look>  (an iconic modded gun - its own "Original" + looks, as a game iconic)
// The looks are those the picker offers the game guns of that model (same filters as the family scan: same line,
// tier rule, no technical/iconic records), one per look name, in TweakDB order - so the same mods always give the
// same names (saves keep them).
//
// Left alone (unchanged behaviour):
//   - game records (SCPVanillaWeapons: the game's own list), our records, names that are not "Items.<one word>"
//     (Give 'Em Guns' runtime copies "GiveEmGuns.Items.X" are made later by CET; the picker maps them to X's looks);
//   - a modded gun that pins its own appearanceName (Enhanced Craft's ~2,800 "<gun> in look X" records - looks of
//     their own would add ~28,000 records; they keep the old behaviour);
//   - an iconic copy of a game iconic (same name + model: SCPIconicCopies' job; if that iconic has no looks, nor does
//     its copy), or a record SCPIconicCopies already gave looks.
// What happened is added to SkinChangerPlus.copyReport.

public abstract class SCPModdedLooks {
  // 1.7.8-test3: returns the guns whose looks are left for on demand (scale guard, see SCPIconicCopies.Make).
  public static func Make(batch: ref<TweakDBBatch>, all: array<ref<TweakDBRecord>>, covered: ref<SCPStrMap>,
                          iconicGroups: ref<SCPStrMap>, suffixes: array<TweakDBID>, mode: Int32,
                          planned: ref<inkHashMap>, report: ref<SCPCopyReport>) -> array<CName> {
    let deferred: array<CName>;
    let keys: array<String>;
    let clusters: ref<SCPStrMap> = SCPStrMap.Create();
    let vkeys: array<Uint64> = SCPVanillaWeapons.Keys();
    let owners: ref<SCPStrMap> = SCPStrMap.Create();     // "Items.<game record>" -> its Items.SCP_ looks, TweakDB order
    let families: ref<SCPStrMap> = SCPStrMap.Create();   // "res:<appearance resource>" -> game guns on it, TweakDB order
    let iconicSigs: ref<SCPStrMap> = SCPStrMap.Create(); // signatures of the game's iconics
    let modded: array<String>;
    let ext: array<TweakDBID> = suffixes;
    ArrayPush(ext, TDBID.Create(".scpInvIcon"));
    ArrayPush(ext, TDBID.Create(".scpLookNameFrom"));
    for rec in all {
      if IsDefined(rec) {
        let id: TweakDBID = rec.GetID();
        let name: String = TDBID.ToStringDEBUG(id);
        report.scanAll += 1;
        if StrBeginsWith(name, "Items.SCP_") {
          report.scanOurs += 1;
          let owner: ref<SCPLookGroup> = owners.Add(SCPInventoryVariants.VanillaIdFor(name));
          ArrayPush(owner.looks, name);
        } else {
          if SCPVanillaWeapons.Has(vkeys, id) {
            report.scanGame += 1;
            let res: String = SCPModdedLooks.ModelOf(name);
            if StrLen(res) > 0 {
              let fam: ref<SCPLookGroup> = families.Add("res:" + res);
              ArrayPush(fam.looks, name);
            }
            if SCPIconicCopies.IsIconic(name) {
              let sig: String = SCPIconicCopies.Signature(name);
              if StrLen(sig) > 0 {
                iconicSigs.Add(sig);
              }
            }
          } else {
            // 1.7.7-test6: test5 had `... && ArraySize(StrSplit(name, ".")) == 2` here - Gary's copyReport put plain
            // one-dot names (Items.Craftable_Rare_Machete_default) in "other", so that last test said no to EVERY name
            // (modded 0; the Archdaemon never got here). It was the only ArraySize() of a call's result in the mod
            // (everywhere else the array is a local first) - the same start-up temporary trouble as GetFlat (chat 011).
            // Now plain string tests, no array; the "other" sample says which test failed.
            let why: String = SCPModdedLooks.NotModdedWhy(name);
            if StrLen(why) == 0 {
              ArrayPush(modded, name);
              if SCPIconicCopies.IsIconic(name) {
                report.scanModIconic += 1;
                if report.scanModIconic <= 4 {
                  report.scanModIconicNames += name + " ";
                }
              }
              if StrLen(report.scanSplitTest) == 0 {
                report.scanSplitTest = SCPModdedLooks.SplitTest(name);
              }
            } else {
              if Equals(why, "ours") {
                report.scanOursLooks += 1;
              } else {
                report.scanOther += 1;
                if report.scanOther <= 3 {
                  report.scanOtherNames += name + " [" + why + "] ";
                }
              }
            }
            if StrContains(name, "Archdaemon") {
              report.archWatch += name + ": scan " + (StrLen(why) == 0 ? "modded" : why) + "; ";
            }
          }
        }
      }
    }
    report.scanModded = ArraySize(modded);
    report.scanFamilies = families.count;
    // 1.7.8-test3 SCALE GUARD: guns that would get looks are grouped by what they are (model, line, tier, iconic or
    // not); a group of more than ClusterMax() (a mass-made set like Iconic Weaponsmith's ~30 versions of one gun) or a
    // gun past the start-up look budget gets its looks on demand (core/SkinOnDemandLooks.reds) - same records, same names.
    for m in modded {
      let k: String = SCPModdedLooks.ClusterKey(m, owners, families, iconicSigs, covered, iconicGroups);
      ArrayPush(keys, k);
      if StrLen(k) > 0 {
        let cl: ref<SCPLookGroup> = clusters.Add(k);
        ArrayPush(cl.looks, m);
      }
    }
    let i: Int32 = 0;
    while i < ArraySize(modded) {
      let defer: Bool = false;
      if StrLen(keys[i]) > 0 {
        let cl2: ref<SCPLookGroup> = clusters.Find(keys[i]);
        if IsDefined(cl2) && ArraySize(cl2.looks) > SCPIconicCopies.ClusterMax() {
          defer = true;
          report.deferredSets += 1;
        } else {
          if report.budgetUsed >= SCPIconicCopies.LookBudget() {
            defer = true;
            report.deferredBudget += 1;
          }
        }
      }
      if defer {
        ArrayPush(deferred, StringToName(modded[i] + "|"));
      } else {
        let before: Int32 = report.moddedLooks;
        SCPModdedLooks.MakeFor(batch, modded[i], owners, families, iconicSigs, covered, iconicGroups, ext, mode, planned, report);
        report.budgetUsed += report.moddedLooks - before;
      }
      i += 1;
    }
    return deferred;
  }

  // 1.7.8-test3: "" when MakeFor would leave the gun alone (the same tests in the same order, nothing counted), else
  // what the gun is: "<model>|<line>|<tier>|I" (iconic) or "...|P".
  public static func ClusterKey(m: String, owners: ref<SCPStrMap>, families: ref<SCPStrMap>, iconicSigs: ref<SCPStrMap>,
                                covered: ref<SCPStrMap>, iconicGroups: ref<SCPStrMap>) -> String {
    let mid: TweakDBID;
    let iconic: Bool;
    let res: String;
    let app: String;
    if IsDefined(covered.Find(m)) || IsDefined(owners.Find(m)) {
      return "";
    }
    iconic = SCPIconicCopies.IsIconic(m);
    if iconic && (IsDefined(iconicGroups.Find(SCPIconicCopies.PrefixFor(m))) || IsDefined(iconicSigs.Find(SCPIconicCopies.Signature(m)))) {
      return "";
    }
    res = SCPModdedLooks.ModelOf(m);
    if StrLen(res) == 0 || !IsDefined(families.Find("res:" + res)) {
      return "";
    }
    app = NameToString(TweakDBInterface.GetCName(TDBID.Create(m + ".appearanceName"), n""));
    if StrLen(app) > 0 && !Equals(app, "None") {
      return "";
    }
    mid = TDBID.Create(m);
    return res + "|" + SCPVariantFamilyResolver.StandaloneLine(mid) + "|" + SCPVariantFamilyResolver.ExtractRarityToken(mid)
      + (iconic ? "|I" : "|P");
  }

  // 1.7.8-test3: what the runtime half (SCPOnDemandLooks) needs, built the same way as at start-up: our Items.SCP_ looks
  // by game record, and the game's guns by model.
  public static func BuildMaps(owners: ref<SCPStrMap>, families: ref<SCPStrMap>) -> Void {
    let vkeys: array<Uint64> = SCPVanillaWeapons.Keys();
    for rec in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      if IsDefined(rec) {
        let id: TweakDBID = rec.GetID();
        let name: String = TDBID.ToStringDEBUG(id);
        if StrBeginsWith(name, "Items.SCP_") {
          // 1.7.10-test9: another mod's copy of one of our looks (Preem's ..__pimp2_PreemTech) is not a look of ours
          if !SCPInventoryVariants.IsOtherModsCopy(name) {
            let owner: ref<SCPLookGroup> = owners.Add(SCPInventoryVariants.VanillaIdFor(name));
            ArrayPush(owner.looks, name);
          }
        } else {
          if SCPVanillaWeapons.Has(vkeys, id) {
            let res: String = SCPModdedLooks.ModelOf(name);
            if StrLen(res) > 0 {
              let fam: ref<SCPLookGroup> = families.Add("res:" + res);
              ArrayPush(fam.looks, name);
            }
          }
        }
      }
    }
  }

  private static func MakeFor(batch: ref<TweakDBBatch>, m: String, owners: ref<SCPStrMap>, families: ref<SCPStrMap>,
                              iconicSigs: ref<SCPStrMap>, covered: ref<SCPStrMap>, iconicGroups: ref<SCPStrMap>,
                              suffixes: array<TweakDBID>, mode: Int32, planned: ref<inkHashMap>,
                              report: ref<SCPCopyReport>) -> Void {
    let iconic: Bool = SCPIconicCopies.IsIconic(m);
    let prefix: String;
    let res: String;
    let fam: ref<SCPLookGroup>;
    let app: String;
    if IsDefined(covered.Find(m)) || IsDefined(owners.Find(m)) {
      report.stCovered += 1;
      if iconic { SCPModdedLooks.NoteIconicLeft(report, m + " left: covered by the iconic copies"); }
      return;                       // SCPIconicCopies gave it looks / it has look records of its own
    }
    if iconic {
      prefix = SCPIconicCopies.PrefixFor(m);
      if IsDefined(iconicGroups.Find(prefix)) || IsDefined(iconicSigs.Find(SCPIconicCopies.Signature(m))) {
        SCPModdedLooks.NoteIconicLeft(report, m + " left: copy of a game iconic");
        return;                     // a copy of a game iconic: SCPIconicCopies decides for those
      }
    } else {
      prefix = SCPInventoryVariants.PinnedPrefix() + StrRight(m, StrLen(m) - 6) + SCPInventoryVariants.PinnedSeparator();
    }
    res = SCPModdedLooks.ModelOf(m);
    if StrLen(res) == 0 {
      report.stNoModel += 1;
      if iconic { SCPModdedLooks.NoteIconicLeft(report, m + " left: no model"); }
      return;
    }
    fam = families.Find("res:" + res);
    if !IsDefined(fam) {
      report.stOwnModel += 1;
      if iconic { SCPModdedLooks.NoteIconicLeft(report, m + " left: own model " + res); }
      return;                       // its own model: no game look fits it
    }
    app = NameToString(TweakDBInterface.GetCName(TDBID.Create(m + ".appearanceName"), n""));
    if StrLen(app) > 0 && !Equals(app, "None") {
      report.moddedPinned += 1;     // a gun in one fixed look (Enhanced Craft): old behaviour
      if iconic { SCPModdedLooks.NoteIconicLeft(report, m + " left: fixed look " + app); }
      return;
    }
    SCPModdedLooks.MakeLooksFor(batch, m, iconic, prefix, fam, owners, suffixes, mode, planned, report);
  }

  // 1.7.8-test3: the making half of MakeFor - also used at runtime for a gun whose looks were left for on demand.
  public static func MakeLooksFor(batch: ref<TweakDBBatch>, m: String, iconic: Bool, prefix: String, fam: ref<SCPLookGroup>,
                                  owners: ref<SCPStrMap>, suffixes: array<TweakDBID>, mode: Int32, planned: ref<inkHashMap>,
                                  report: ref<SCPCopyReport>) -> Void {
    let mid: TweakDBID = TDBID.Create(m);
    let seen: array<String>;
    let line: String;
    let rarity: String;
    line = SCPVariantFamilyResolver.StandaloneLine(mid);
    rarity = SCPVariantFamilyResolver.ExtractRarityToken(mid);
    let made: Int32 = 0;
    // 1.7.7-test4 (Archdaemon Revolver, Nexus 21046, EconomicSafe25): a modded ICONIC whose own look comes from a
    // visualTag only (Items.Reveille_Archdaemon: $base Preset_Overture_Default + visualTags [Kerry_Overture], no
    // appearanceName) is wearing one of the family's iconic looks already - Kerry's. That look's record is still made
    // (a save may hold it), but the gun is told which one it is (.scpOwnLook) so the picker lists it once, as
    // "Original", and that "Original" cell gets the look's picture.
    let ownTags: array<CName>;
    let ownLookId: String = "";
    let ownLookPic: CName = n"";
    if iconic {
      ownTags = TweakDBInterface.GetCNameArray(TDBID.Create(m + ".visualTags"));
    }
    for c in fam.looks {
      let cid: TweakDBID = TDBID.Create(c);
      let cr: String = SCPVariantFamilyResolver.ExtractRarityToken(cid);
      if Equals(SCPVariantFamilyResolver.StandaloneLine(cid), line)
         && (Equals(cr, rarity) || (StrLen(rarity) > 0 && StrLen(cr) == 0))
         && !SCPVariantFamilyResolver.IsKnownTechnicalVariant(cid)
         && !SCPIconicCopies.IsIconic(c) {
        let own: ref<SCPLookGroup> = owners.Find(c);
        if IsDefined(own) {
          for look in own.looks {
            let lookName: String = SCPInventoryVariants.PinnedAppearance(look);
            if StrLen(lookName) > 0 && !ArrayContains(seen, lookName) {
              ArrayPush(seen, lookName);
              let madeId: String = SCPModdedLooks.MakeLook(batch, m, prefix, lookName, look, suffixes, mode, planned, report);
              if StrLen(madeId) > 0 {
                made += 1;
                if StrLen(ownLookId) == 0 && ArraySize(ownTags) > 0 && SCPModdedLooks.IsOwnLook(look, ownTags) {
                  ownLookId = madeId;
                  ownLookPic = TweakDBInterface.GetCName(TDBID.Create(look + ".scpSkinIconPart"), n"");
                }
              }
            }
          }
        }
      }
    }
    if made > 0 {
      report.moddedGuns += 1;
      if StrLen(report.moddedSample) == 0 {
        report.moddedSample = m + " (" + IntToString(made) + " looks)";
      }
    }
    if iconic {
      let note: String = m + " " + IntToString(made);
      if StrLen(ownLookId) > 0 {
        SCPModdedLooks.SetGunFlat(batch, m + ".scpOwnLook", ToVariant(ownLookId), mode, planned, report);
        note += " own=" + StrRight(ownLookId, StrLen(ownLookId) - StrLen(prefix));
        if NotEquals(ownLookPic, n"")
            && Equals(TweakDBInterface.GetCName(TDBID.Create(m + ".scpSkinIconPart"), n""), n"") {
          SCPModdedLooks.SetGunFlat(batch, m + ".scpSkinIconPart", ToVariant(ownLookPic), mode, planned, report);
        }
      }
      SCPModdedLooks.NoteIconic(report, note);
    }
  }

  // 1.7.7-test5: a record's model (appearanceResourceName) read with the game's TYPED getter, "" if none. Until test4
  // this scan used SCPVariantFamilyResolver.GetAppearanceResourceName (TweakDBInterface.GetFlat + IsDefined + ToString
  // of a Variant) - the read test7 caught failing inside start-up loops (HANDOFF chat 011); Gary's test4 copyReport
  // showed the scan rejecting every modded gun before the fixed-look check (0 counted, Enhanced Craft's pinned guns too).
  public static func ModelOf(record: String) -> String {
    let res: String = NameToString(TweakDBInterface.GetCName(TDBID.Create(record + ".appearanceResourceName"), n""));
    if Equals(res, "None") {
      return "";
    }
    return res;
  }

  // 1.7.7-test6: why a record that is not a game gun and not one of our Items.SCP_ looks is NOT a modded gun, "" if it
  // is one ("Items.<one word>", not ours). Plain string tests - no StrSplit array (see the scan above).
  public static func NotModdedWhy(name: String) -> String {
    if !StrBeginsWith(name, "Items.") {
      return "not Items.";
    }
    if StrBeginsWith(name, "Items.SCP") {
      return "ours";
    }
    let rest: String = StrRight(name, StrLen(name) - 6);
    if StrLen(rest) == 0 {
      return "empty";
    }
    if StrContains(rest, ".") {
      return "more dots";
    }
    return "";
  }

  // 1.7.7-test6: proof for the next copyReport - test5's dot count (ArraySize of StrSplit's result, inline) next to
  // the same split kept in a local first, for the first modded gun. Both should say 2.
  public static func SplitTest(name: String) -> String {
    let parts: array<String> = StrSplit(name, ".");
    let nLocal: Int32 = ArraySize(parts);
    let nInline: Int32 = ArraySize(StrSplit(name, "."));
    return name + " inline " + IntToString(nInline) + " local " + IntToString(nLocal);
  }

  // 1.7.7-test4: a look whose iconic (scpLookFrom) wears exactly the gun's own visualTags is the gun's own look.
  private static func IsOwnLook(look: String, ownTags: array<CName>) -> Bool {
    let from: String = TweakDBInterface.GetString(TDBID.Create(look + ".scpLookFrom"), "");
    let tags: array<CName>;
    if StrLen(from) == 0 {
      return false;
    }
    tags = TweakDBInterface.GetCNameArray(TDBID.Create(from + ".visualTags"));
    if ArraySize(tags) != ArraySize(ownTags) {
      return false;
    }
    for t in tags {
      if !ArrayContains(ownTags, t) {
        return false;
      }
    }
    return true;
  }

  // The look prefix a modded gun's own looks get: Items.SCPI_<gun>__ (iconic) or Items.SCP_<gun>__.
  public static func PrefixOf(m: String, iconic: Bool) -> String {
    if iconic {
      return SCPIconicCopies.PrefixFor(m);
    }
    return SCPInventoryVariants.PinnedPrefix() + StrRight(m, StrLen(m) - 6) + SCPInventoryVariants.PinnedSeparator();
  }

  // One flat on the modded gun's own record, unless that flat's TweakDBID is taken (exists, or planned in this batch).
  private static func SetGunFlat(batch: ref<TweakDBBatch>, flat: String, value: Variant, mode: Int32,
                                 planned: ref<inkHashMap>, report: ref<SCPCopyReport>) -> Void {
    let id: TweakDBID = TDBID.Create(flat);
    let key: Uint64 = TDBID.ToNumber(id);
    if planned.KeyExist(key) || (mode > 0 && SCPIconicCopies.FlatExists(id, mode)) {
      return;
    }
    planned.Insert(key, report);
    batch.SetFlat(StringToName(flat), value);
  }

  // The first few modded iconics, each with the looks made for it - read with the CET copyReport line.
  private static func NoteIconic(report: ref<SCPCopyReport>, note: String) -> Void {
    if StrContains(note, "Archdaemon") {
      report.archWatch += "looks " + note + "; ";
    }
    report.moddedIconics += 1;
    if report.moddedIconics <= 6 {
      report.moddedIconicNames += note + "; ";
    }
  }

  private static func NoteIconicLeft(report: ref<SCPCopyReport>, note: String) -> Void {
    if StrContains(note, "Archdaemon") {
      report.archWatch += note + "; ";
    }
    report.moddedIconicsLeft += 1;
    if report.moddedIconicsLeft <= 4 {
      report.moddedIconicLeftNames += note + "; ";
    }
  }

  // The look record a modded iconic wears as "Original" (the record that would show the same look again), "" if none.
  // The picker reads it from the gun's own record (Items.X - also for a Give 'Em Guns copy, GiveEmGuns.Items.X).
  public static func OwnLookOf(baseId: String) -> String {
    let parts: array<String> = StrSplit(baseId, ".");
    if ArraySize(parts) < 2 {
      return "";
    }
    return TweakDBInterface.GetString(TDBID.Create("Items." + parts[ArraySize(parts) - 1] + ".scpOwnLook"), "");
  }

  // Same naming and clash rules as the iconic copies: the first name, or once the capitalised backup name.
  // The record made, "" if none (1.7.7-test4: was a Bool).
  private static func MakeLook(batch: ref<TweakDBBatch>, m: String, prefix: String, lookName: String, look: String,
                               suffixes: array<TweakDBID>, mode: Int32, planned: ref<inkHashMap>,
                               report: ref<SCPCopyReport>) -> String {
    let idStr: String = prefix + lookName;
    let id: TweakDBID = TDBID.Create(idStr);
    if IsDefined(TweakDBInterface.GetRecord(id)) {
      return "";
    }
    let clash: Bool = SCPIconicCopies.Clashes(id, suffixes, mode, planned, report);
    if clash {
      let backup: String = prefix + StrUpper(StrLeft(lookName, 1)) + StrRight(lookName, StrLen(lookName) - 1);
      if StrCmp(backup, idStr) != 0 && !IsDefined(TweakDBInterface.GetRecord(TDBID.Create(backup)))
          && !SCPIconicCopies.Clashes(TDBID.Create(backup), suffixes, mode, planned, report) {
        idStr = backup;
        id = TDBID.Create(backup);
        clash = false;
      }
    }
    if clash {
      report.moddedSkipped += 1;
      return "";
    }
    if !batch.CloneRecord(StringToName(idStr), TDBID.Create(m)) {
      return "";
    }
    SCPIconicCopies.CopyLookFlats(batch, look, idStr);
    let nameFrom: String = TweakDBInterface.GetString(TDBID.Create(look + ".scpLookNameFrom"), "");
    if StrLen(nameFrom) > 0 {
      batch.SetFlat(StringToName(idStr + ".scpLookNameFrom"), ToVariant(nameFrom));
    }
    batch.UpdateRecord(id);
    report.moddedLooks += 1;
    if report.keepNames {
      ArrayPush(report.madeNames, idStr);
    }
    return idStr;
  }

  // Give 'Em Guns (Nexus 22200) copies each modded gun X at every start as "GiveEmGuns.Items.X" (its CET part, after
  // our start-up), and NPCs/loot hand out THAT record. "Items.X" for one of those, "" for anything else.
  public static func GegOrigin(recordId: String) -> String {
    if StrBeginsWith(recordId, "GiveEmGuns.Items.") {
      return StrRight(recordId, StrLen(recordId) - 11);
    }
    return "";
  }

  // 1.7.5-test8: the Give 'Em Guns copy a gun in one of our looks came from - its saved original look (SCPExtrasSystem,
  // first skin change) when that is "GiveEmGuns.<the look's own record>" and still exists (GEG installed). "" otherwise:
  // then "Original" / RESTORE DEFAULT use the record itself (Items.X), which exists without GEG.
  public static func GegOriginal(itemId: ItemID, baseId: String) -> String {
    let extras: ref<SCPExtrasSystem> = SCPExtrasSystem.Get(GetGameInstance());
    let orig: String;
    if !IsDefined(extras) {
      return "";
    }
    orig = extras.OriginalLook(itemId);
    if StrLen(SCPModdedLooks.GegOrigin(orig)) == 0
        || StrCmp(SCPModdedLooks.GegOrigin(orig), SCPInventoryVariants.VanillaIdFor(baseId)) != 0
        || !SCPInventoryVariants.RecordExists(orig) {
      return "";
    }
    return orig;
  }

  // The picker's "Original" cell (the record itself, Items.X) pointed at that copy instead. A new list - the cached
  // one is shared.
  public static func WithGegOriginal(itemId: ItemID, baseId: String, variants: array<ref<SCPVariantOption>>) -> array<ref<SCPVariantOption>> {
    let geg: String = SCPModdedLooks.GegOriginal(itemId, baseId);
    let own: String = SCPInventoryVariants.VanillaIdFor(baseId);
    let out: array<ref<SCPVariantOption>>;
    if StrLen(geg) == 0 {
      return variants;
    }
    for v in variants {
      if StrCmp(v.id, own) == 0 {
        ArrayPush(out, SCPVariantOption.Create(geg, v.label, 0));
      } else {
        ArrayPush(out, v);
      }
    }
    return out;
  }

  // The saved seed when the cell's target is that copy (so the look comes back too); 0 otherwise.
  public static func GegOriginalSeed(itemId: ItemID, baseId: String, targetId: String) -> Uint32 {
    let extras: ref<SCPExtrasSystem> = SCPExtrasSystem.Get(GetGameInstance());
    let geg: String = SCPModdedLooks.GegOriginal(itemId, baseId);
    if StrLen(geg) == 0 || StrCmp(geg, targetId) != 0 || !IsDefined(extras) {
      return 0u;
    }
    return extras.OriginalSeed(itemId);
  }

  // The record name of a gun the game hands us. TDBID.ToStringDEBUG only knows names TweakXL or the game know; a
  // Give 'Em Guns copy is made by CET, so its name may come back unresolved ("<TDBID:...>"). Then try every modded
  // gun's "GiveEmGuns." name and compare the numbers.
  public static func RecordName(id: TweakDBID) -> String {
    let name: String = TDBID.ToStringDEBUG(id);
    if StrBeginsWith(name, "Items.") || StrBeginsWith(name, "GiveEmGuns.") || StrLen(name) == 0 {
      return name;
    }
    // 1.7.9-test6: a game gun whose name the game does not know (core/SkinRecordNames.reds - the Warden Pimp/Military/Neon)
    let known: String = SCPRecordNames.Of(id);
    if StrBeginsWith(known, "Items.") {
      return known;
    }
    let want: Uint64 = SCPVanillaWeapons.KeyOf(id);
    for rec in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      if IsDefined(rec) {
        let other: String = TDBID.ToStringDEBUG(rec.GetID());
        if StrBeginsWith(other, "Items.") && !StrBeginsWith(other, "Items.SCP") {
          if SCPVanillaWeapons.KeyOf(TDBID.Create("GiveEmGuns." + other)) == want {
            return "GiveEmGuns." + other;
          }
        }
      }
    }
    return name;
  }
}
