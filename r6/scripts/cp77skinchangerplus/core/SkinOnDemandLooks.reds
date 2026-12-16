// 1.7.8-test3: LOOKS ON DEMAND for mass-made weapon sets (T3CHN0FR34K, Nexus 11 Nov 2026).
//
// Iconic Weaponsmith (Nexus 36221) pre-builds ~7,000 weapon records, one per "convert to iconic" result (about 30 per
// gun, all tagged IconicWeapon). 1.7.7 gave each of them its own look records at start-up - ~10 per gun, ~70,000 in all:
// 135-150 s in SCPIconicRecords, +5 GB of memory and 700+ TweakXL "hash collision" warnings (statistical: millions of
// new names, see HANDOFF). Now SCPIconicCopies.Make / SCPModdedLooks.Make leave the guns of such sets (and any gun past
// a start-up budget) for later and write their names into the flat SkinChangerPlus.deferredGuns. Here, the first time
// one of those guns is looked at in the inventory (the picker works out its looks), its look records are made - the
// SAME records with the SAME names as at start-up, by the same code (MakeCopyLooks / MakeLooksFor), in a small batch
// of their own (a gun has 10-30 looks: a few milliseconds).
//
// Saves: an item that wears one of these records needs the record before the save loads. The CET half
// (on_demand.lua) writes the gun's name to on-demand-guns.txt when it gives the player an item on one of these
// records, and at every start (first CET update, at the main menu - before any save can load, and after every CET
// mod's onInit, so Give 'Em Guns never copies them) asks Ensure() to make that gun's looks again.

public class SCPOnDemandLooks extends ScriptableService {
  private let m_loaded: Bool;
  private let m_deferred: ref<SCPStrMap>;       // "Items.<gun>" -> base ("Items.<iconic>" for copies, "" modded)
  private let m_count: Int32;
  private let m_done: ref<SCPStrMap>;           // guns handled this session
  private let m_mapsBuilt: Bool;
  private let m_owners: ref<SCPStrMap>;
  private let m_families: ref<SCPStrMap>;
  private let m_suffixes: array<TweakDBID>;
  private let m_mode: Int32;
  private let m_modeChecked: Bool;
  private let m_guns: Int32;
  private let m_looks: Int32;

  public static func Get() -> ref<SCPOnDemandLooks> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPOnDemandLooks") as SCPOnDemandLooks;
  }

  private func Load() -> Void {
    let entries: array<CName>;
    let left: String;
    let right: String;
    if this.m_loaded {
      return;
    }
    this.m_loaded = true;
    this.m_deferred = SCPStrMap.Create();
    this.m_done = SCPStrMap.Create();
    entries = TweakDBInterface.GetCNameArray(TDBID.Create(NameToString(SCPIconicCopies.DeferredFlat())));
    for e in entries {
      if StrSplitFirst(NameToString(e), "|", left, right) {
        let node: ref<SCPLookGroup> = this.m_deferred.Add(left);
        node.base = right;
      }
    }
    this.m_count = this.m_deferred.count;
  }

  // How many guns get their looks on demand (0 on most setups: then nothing here ever runs).
  public func DeferredCount() -> Int32 {
    this.Load();
    return this.m_count;
  }

  // Guns / looks made on demand this session (for the CET log line).
  public func MadeGuns() -> Int32 { return this.m_guns; }
  public func MadeLooks() -> Int32 { return this.m_looks; }

  // "Items.<gun>" when recordId is one of the looks of a gun that gets them on demand, else "". Lua asks this when it
  // gives the player an item, to remember the gun for the next start.
  public func OnDemandGun(recordId: String) -> String {
    let gun: String;
    this.Load();
    if this.m_count == 0 || !StrBeginsWith(recordId, "Items.SCP") {
      return "";
    }
    gun = SCPInventoryVariants.VanillaIdFor(recordId);
    if StrCmp(gun, recordId) == 0 || !IsDefined(this.m_deferred.Find(gun)) {
      return "";
    }
    return gun;
  }

  // The maps the modded-gun half needs (one scan of the weapon records). CET calls this at the main menu when there
  // is anything on demand, so the first inventory visit has no wait.
  public func Prewarm() -> Void {
    this.Load();
    if this.m_count > 0 {
      this.BuildMaps();
    }
  }

  private func BuildMaps() -> Void {
    if this.m_mapsBuilt {
      return;
    }
    this.m_mapsBuilt = true;
    this.m_owners = SCPStrMap.Create();
    this.m_families = SCPStrMap.Create();
    SCPModdedLooks.BuildMaps(this.m_owners, this.m_families);
  }

  private func Mode(sample: String) -> Int32 {
    if !this.m_modeChecked && StrLen(sample) > 0 {
      this.m_modeChecked = true;
      this.m_mode = SCPIconicCopies.PickFlatTest(sample, new SCPCopyReport());
    }
    return this.m_mode;
  }

  // Makes the looks of one gun if it is one that gets them on demand and they are not made yet. Returns how many looks
  // were made. "GiveEmGuns.Items.X" is X.
  public func Ensure(gunIn: String) -> Int32 {
    let gun: String = gunIn;
    let node: ref<SCPLookGroup>;
    let report: ref<SCPCopyReport>;
    let batch: ref<TweakDBBatch>;
    let planned: ref<inkHashMap>;
    let made: Int32;
    this.Load();
    if this.m_count == 0 {
      return 0;
    }
    if StrLen(SCPModdedLooks.GegOrigin(gun)) > 0 {
      gun = SCPModdedLooks.GegOrigin(gun);
    }
    node = this.m_deferred.Find(gun);
    if !IsDefined(node) || IsDefined(this.m_done.Find(gun)) || !SCPInventoryVariants.RecordExists(gun) {
      return 0;
    }
    this.m_done.Add(gun);
    if ArraySize(this.m_suffixes) == 0 {
      let fields: array<String> = SCPIconicCopies.FieldNames();
      for n in fields {
        ArrayPush(this.m_suffixes, TDBID.Create("." + n));
      }
    }
    report = new SCPCopyReport();
    report.keepNames = true;
    planned = new inkHashMap();
    batch = TweakDBManager.StartBatch();
    if StrLen(node.base) > 0 {
      // an iconic copy: the base iconic's own look records, in TweakDB order (as at start-up)
      let prefix: String = SCPIconicCopies.PrefixFor(node.base);
      let groups: ref<SCPStrMap> = SCPStrMap.Create();
      let group: ref<SCPLookGroup> = groups.Add(prefix);
      let cache: ref<SCPVariantCache> = SCPVariantCache.Get();
      let names: array<String>;
      if IsDefined(cache) {
        names = cache.GetIconicLookNames();
      }
      for n in names {
        if StrBeginsWith(n, prefix) {
          ArrayPush(group.looks, n);
        }
      }
      if ArraySize(group.looks) > 0 {
        SCPIconicCopies.MakeCopyLooks(batch, gun, node.base, this.m_suffixes, this.Mode(group.looks[0]), planned, report, groups);
      }
    } else {
      // a modded gun on a game gun's model: that model's looks, same filters as at start-up
      let iconic: Bool = SCPIconicCopies.IsIconic(gun);
      let res: String = SCPModdedLooks.ModelOf(gun);
      let fam: ref<SCPLookGroup>;
      let ext: array<TweakDBID> = this.m_suffixes;
      this.BuildMaps();
      ArrayPush(ext, TDBID.Create(".scpInvIcon"));
      ArrayPush(ext, TDBID.Create(".scpLookNameFrom"));
      if StrLen(res) > 0 {
        fam = this.m_families.Find("res:" + res);
      }
      if IsDefined(fam) {
        let sample: String = "";
        let cache2: ref<SCPVariantCache> = SCPVariantCache.Get();
        let names2: array<String>;
        if IsDefined(cache2) {
          names2 = cache2.GetIconicLookNames();
        }
        if ArraySize(names2) > 0 {
          sample = names2[0];
        }
        SCPModdedLooks.MakeLooksFor(batch, gun, iconic, SCPModdedLooks.PrefixOf(gun, iconic), fam, this.m_owners, ext,
          this.Mode(sample), planned, report);
      }
    }
    made = ArraySize(report.madeNames);
    if made == 0 {
      return 0;
    }
    batch.Commit();
    if !IsDefined(TweakDBInterface.GetRecord(TDBID.Create(report.madeNames[0]))) {
      SCPExtras.Log("looks on demand for " + gun + ": the batch did not apply (" + report.madeNames[0] + " missing)");
      return 0;
    }
    this.m_guns += 1;
    this.m_looks += made;
    let cache3: ref<SCPVariantCache> = SCPVariantCache.Get();
    if IsDefined(cache3) {
      cache3.AddMadeLooks(report.madeNames);
    }
    SCPExtras.Log("looks made on demand for " + gun + ": " + IntToString(made) + " (skipped, name clash: "
      + IntToString(report.skipped + report.moddedSkipped) + ")");
    return made;
  }
}
