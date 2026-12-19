// SCP appearances use Items.SCP_* / Items.SCPI_*; SSS uses Items.SSS_*.
// Everything that executes or persists belongs to Skin Shaker.
public class SSVariantOption extends IScriptable {
  public let id: String;
  public let label: String;
  public let record: TweakDBID;
  public static func Create(id: String, label: String) -> ref<SSVariantOption> {
    let v = new SSVariantOption();
    v.id = id;
    v.label = label;
    v.record = TDBID.Create(id);
    return v;
  }
  public func Source() -> String {
    if StrBeginsWith(this.id, "native:") { return "native"; };
    if StrBeginsWith(this.id, "Items.SSS_w_att_scope_") { return "SSS"; };
    if StrBeginsWith(this.id, "Items.SCP_") || StrBeginsWith(this.id, "Items.SCPI_") { return "SCP"; };
    return "";
  }

  public static func Native(id: TweakDBID, label: String) -> ref<SSVariantOption> {
    let v = new SSVariantOption();
    v.id = "native:" + ToString(SSRecordNames.Key(id));
    v.label = label;
    v.record = id;
    return v;
  }

}

public class SSNameEntry extends IScriptable {
  public let name: String;
}

public class SSRecordNames extends ScriptableService {
  private let m_names: ref<inkHashMap>;
  private let m_built: Bool;

  public static func Get() -> ref<SSRecordNames> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SSRecordNames") as SSRecordNames;
  }

  public static func ShippedLooks() -> array<CName> {
    let values = TweakDBInterface.GetCNameArray(t"SkinShaker.shippedLookNames");
    return values;
  }

  // Optional scope pack declares its actual generated record IDs. The base
  // installation has no dependency on the pack or the legacy REDscript.
  public static func CustomScopeLooks() -> array<CName> {
    return TweakDBInterface.GetCNameArray(t"SkinShaker.customScopeLookNames");
  }

  public static func Key(id: TweakDBID) -> Uint64 {
    return TDBID.ToNumber(id) & 1099511627775ul;
  }

  // Only accept exact original parents of the cosmetic resource records.
  public static func Parent(name: String) -> String {
    let start: Int32;
    let parts: array<String>;
    if StrBeginsWith(name, "Items.SSS_w_att_scope_") {
      start = StrLen("Items.SSS_");
    } else {
      if StrBeginsWith(name, "Items.SCP_") {
        start = StrLen("Items.SCP_");
      } else {
        if !StrBeginsWith(name, "Items.SCPI_") { return ""; };
        start = StrLen("Items.SCPI_");
      };
    };
    parts = StrSplit(StrMid(name, start, StrLen(name) - start), "__");
    if ArraySize(parts) != 2 { return ""; };
    return "Items." + parts[0];
  }

  private func Remember(name: String) -> Void {
    let key: Uint64 = SSRecordNames.Key(TDBID.Create(name));
    let entry: ref<SSNameEntry>;
    if StrLen(name) == 0 { return; };
    if this.m_names.KeyExist(key) {
      entry = this.m_names.Get(key) as SSNameEntry;
      // Avoid guessing at an ambiguous hash: remove the name instead.
      if IsDefined(entry) && !Equals(entry.name, name) { entry.name = ""; };
      return;
    };
    entry = new SSNameEntry();
    entry.name = name;
    this.m_names.Insert(key, entry);
  }

  private func Build() -> Void {
    let name: String;
    this.m_names = new inkHashMap();
    this.m_built = true;
    let looks = SSRecordNames.ShippedLooks();
    let count = ArraySize(looks);
    if count < 0 || count > 20000 { return; };
    let custom = SSRecordNames.CustomScopeLooks();
    if ArraySize(custom) <= 2048 {
      for value in custom { ArrayPush(looks, value); };
    };
    for value in looks {
      name = NameToString(value);
      if IsDefined(TweakDBInterface.GetRecord(TDBID.Create(name))) {
        this.Remember(name);
        this.Remember(SSRecordNames.Parent(name));
      };
    };
  }

  public static func Of(id: TweakDBID) -> String {
    let name: String = TDBID.ToStringDEBUG(id);
    let service: ref<SSRecordNames>;
    let entry: ref<SSNameEntry>;
    let key: Uint64;
    if StrLen(name) > 0 && !StrBeginsWith(name, "<") && !Equals(name, "None") { return name; };
    service = SSRecordNames.Get();
    if !IsDefined(service) { return name; };
    if !service.m_built { service.Build(); };
    key = SSRecordNames.Key(id);
    if service.m_names.KeyExist(key) {
      entry = service.m_names.Get(key) as SSNameEntry;
      if IsDefined(entry) && StrLen(entry.name) > 0 { return entry.name; };
    };
    return name;
  }
}

public class SSNativeFamily extends IScriptable {
  public let resource: String;
  public let records: array<TweakDBID>;
}

public class SSNativeCatalogue extends ScriptableService {
  private let m_families: ref<inkHashMap>;

  public static func Get() -> ref<SSNativeCatalogue> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SSNativeCatalogue") as SSNativeCatalogue;
  }

  private func Build() -> Void {
    this.m_families = new inkHashMap();
    let keys = SSNativeWeapons.Keys();
    let records = TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record");
    for record in records {
      if IsDefined(record) {
        let id = record.GetID();
        if SSNativeWeapons.Has(keys, id) {
          let resource = SSInventoryVariants.Resource(id);
          if StrLen(resource) > 0 {
            let key = SSRecordNames.Key(TDBID.Create(resource));
            let family: ref<SSNativeFamily>;
            if this.m_families.KeyExist(key) {
              family = this.m_families.Get(key) as SSNativeFamily;
            } else {
              family = new SSNativeFamily();
              family.resource = resource;
              this.m_families.Insert(key, family);
            };
            if IsDefined(family) && Equals(family.resource, resource) {
              ArrayPush(family.records, id);
              let i = ArraySize(family.records) - 1;
              while i > 0 && SSRecordNames.Key(family.records[i - 1]) > SSRecordNames.Key(id) {
                family.records[i] = family.records[i - 1];
                i -= 1;
              };
              family.records[i] = id;
            };
          };
        };
      };
    };
  }

  public func Candidates(resource: String) -> array<TweakDBID> {
    let empty: array<TweakDBID>;
    if !IsDefined(this.m_families) { this.Build(); };
    let key = SSRecordNames.Key(TDBID.Create(resource));
    if this.m_families.KeyExist(key) {
      let family = this.m_families.Get(key) as SSNativeFamily;
      if IsDefined(family) && Equals(family.resource, resource) { return family.records; };
    };
    return empty;
  }
}

public abstract class SSInventoryVariants {
  public static func Resource(id: TweakDBID) -> String {
    let res: String = NameToString(TweakDBInterface.GetCName(id + t".appearanceResourceName", n""));
    return Equals(res, "None") ? "" : res;
  }

  private static func IsIconic(id: TweakDBID) -> Bool {
    let tags = TweakDBInterface.GetCNameArray(id + t".tags");
    return ArrayContains(tags, n"IconicWeapon");
  }

  // Shared .app does not imply these distinct weapon lines are interchangeable.
  private static func Line(name: String) -> String {
    let lower: String = StrLower(name);
    if StrContains(lower, "preset_saratoga_arasaka_20") { return "shigure"; };
    if StrContains(lower, "preset_masamune_arasaka_20") { return "nowaki"; };
    if StrContains(lower, "preset_nue_arasaka_20") { return "tamayura"; };
    if StrContains(lower, "preset_knife_boar_carver") { return "boarcarver"; };
    return "";
  }

  private static func Tag(name: String) -> String {
    let parts: array<String> = StrSplit(name, "__");
    return ArraySize(parts) == 2 ? parts[1] : "";
  }

  public static func Appearance(id: TweakDBID) -> String {
    let result = NameToString(TweakDBInterface.GetCName(id + t".appearanceName", n""));
    return Equals(result, "None") ? "" : result;
  }

  // Native donors are selected from actual TweakDB dependencies, not names.
  // CNames compare by hash; only label construction needs their text.
  private static func SameTags(a: array<CName>, b: array<CName>) -> Bool {
    for tag in a { if !ArrayContains(b, tag) { return false; }; };
    for tag in b { if !ArrayContains(a, tag) { return false; }; };
    return true;
  }

  private static func NativeAppearance(id: TweakDBID) -> CName {
    return TweakDBInterface.GetCName(id + t".appearanceName", n"");
  }

  private static func Covered(id: TweakDBID, seen: array<TweakDBID>) -> Bool {
    let tags = TweakDBInterface.GetCNameArray(id + t".visualTags");
    let explicit = SSInventoryVariants.NativeAppearance(id);
    for other in seen {
      if id == other { return true; };
      // Explicit native appearances are retained unless the same explicit
      // appearance and visual tags are already represented. An implicit
      // donor is a member of its tag group, not a specific SCP sub-variant.
      if SSInventoryVariants.SameTags(tags, TweakDBInterface.GetCNameArray(other + t".visualTags")) {
        if Equals(explicit, n"") || Equals(explicit, SSInventoryVariants.NativeAppearance(other)) { return true; };
      };
    };
    return false;
  }

  private static func NativeLabel(id: TweakDBID) -> String {
    let label = SSInventoryVariants.Appearance(id);
    if StrLen(label) > 0 { return StrReplace(label, "_", " "); };
    let tags = TweakDBInterface.GetCNameArray(id + t".visualTags");
    for tag in tags {
      let name = NameToString(tag);
      if StrLen(name) > 0 && !Equals(name, "None") {
        if StrLen(label) > 0 { label = label + " / "; };
        label = label + StrReplace(name, "_", " ");
      };
    };
    return StrLen(label) > 0 ? label : "Native appearance";
  }

  private static func EligibleDonor(id: TweakDBID) -> Bool {
    let tags = TweakDBInterface.GetCNameArray(id + t".tags");
    if ArrayContains(tags, n"Quest") || ArrayContains(tags, n"HideInUI")
      || ArrayContains(tags, n"IgnoreInventory") || ArrayContains(tags, n"HideInBackpackUI")
      || ArrayContains(tags, n"Left_Hand") || ArrayContains(tags, n"CPO") { return false; };
    let visual = TweakDBInterface.GetCNameArray(id + t".visualTags");
    if ArraySize(visual) == 0 && Equals(SSInventoryVariants.NativeAppearance(id), n"") { return false; };
    let rec = TweakDBInterface.GetItemRecord(id);
    let player = GetPlayer(GetGameInstance());
    if !IsDefined(rec) || !IsDefined(player) { return false; };
    let path = TweakDBInterface.GetString(id + t".iconPath", "");
    if StrLen(path) == 0 {
      path = UIInventoryItemsManager.ResolveItemIconName(id, rec, player);
    };
    if StrLen(path) == 0 { return false; };
    let icon = TweakDBInterface.GetUIIconRecord(TDBID.Create(path));
    if !IsDefined(icon) && !StrBeginsWith(path, "UIIcon.") {
      icon = TweakDBInterface.GetUIIconRecord(TDBID.Create("UIIcon." + path));
    };
    return IsDefined(icon) && ResRef.IsValid(icon.AtlasResourcePath()) && !Equals(icon.AtlasPartName(), n"");
  }

  // Those resources are used by distinct model lines. Their individual
  // shipped SCP options already use the reviewed line mapping. Do not infer
  // cross-line compatibility from a shared resource for new native donors.
  private static func AmbiguousResource(resource: String) -> Bool {
    return Equals(resource, SSInventoryVariants.Resource(t"Items.Preset_Nue_Default"))
      || Equals(resource, SSInventoryVariants.Resource(t"Items.Preset_Masamune_Default"))
      || Equals(resource, SSInventoryVariants.Resource(t"Items.Preset_Saratoga_Default"))
      || Equals(resource, SSInventoryVariants.Resource(t"Items.Preset_Knife_Default"));
  }

  private static func SameNativeModel(a: TweakDBID, b: TweakDBID) -> Bool {
    let source = TweakDBInterface.GetItemRecord(a);
    let donor = TweakDBInterface.GetItemRecord(b);
    if !IsDefined(source) || !IsDefined(donor) || !IsDefined(source.ItemType()) || !IsDefined(donor.ItemType()) { return false; };
    return Equals(TweakDBInterface.GetCName(a + t".appearanceResourceName", n""), TweakDBInterface.GetCName(b + t".appearanceResourceName", n""))
      && Equals(TweakDBInterface.GetCName(a + t".entityName", n""), TweakDBInterface.GetCName(b + t".entityName", n""))
      && source.ItemType().GetID() == donor.ItemType().GetID();
  }

  // Explicit resource-pack provenance is stronger than implicit visual tags.
  // Leave native/native deduplication independent of the user's pack filter.
  private static func PackDonors(packed: array<TweakDBID>) -> array<TweakDBID> {
    let result: array<TweakDBID>;
    let source: String;
    for proxy in packed {
      source = TweakDBInterface.GetString(proxy + t".scpLookFrom", "");
      if StrLen(source) > 0 { ArrayPush(result, TDBID.Create(source)); };
    };
    return result;
  }

  private static func NativeOptions(baseId: TweakDBID, resource: String, seen: array<TweakDBID>) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let catalogue = SSNativeCatalogue.Get();
    if !IsDefined(catalogue) || !SSNativeWeapons.IsKnown(baseId) || SSInventoryVariants.AmbiguousResource(resource) { return result; };
    let nativeSeen: array<TweakDBID>;
    ArrayPush(nativeSeen, baseId);
    let settings = SSPaletteService.Get();
    let hideCovered = !IsDefined(settings) || settings.HideCoveredNativeLooks();
    let packedDonors: array<TweakDBID>;
    if hideCovered { packedDonors = SSInventoryVariants.PackDonors(seen); };
    let candidates = catalogue.Candidates(resource);
    for id in candidates {
      if SSInventoryVariants.SameNativeModel(baseId, id) && !SSInventoryVariants.Covered(id, nativeSeen)
        && (!hideCovered || (!ArrayContains(packedDonors, id) && !SSInventoryVariants.Covered(id, seen)))
        && SSInventoryVariants.EligibleDonor(id) {
        ArrayPush(result, SSVariantOption.Native(id, SSInventoryVariants.NativeLabel(id)));
        ArrayPush(nativeSeen, id);
      };
    };
    return result;
  }

  public static func GetVariants(base: String) -> array<ref<SSVariantOption>> {
    let options = SSInventoryVariants.Options(TDBID.Create(base), base, false);
    return options;
  }

  public static func GetIconicVariants(base: String) -> array<ref<SSVariantOption>> {
    let options = SSInventoryVariants.Options(TDBID.Create(base), base, true);
    return options;
  }

  public static func GetVariantsById(id: TweakDBID) -> array<ref<SSVariantOption>> {
    return SSInventoryVariants.Options(id, SSRecordNames.Of(id), false);
  }

  public static func GetIconicVariantsById(id: TweakDBID) -> array<ref<SSVariantOption>> {
    return SSInventoryVariants.Options(id, SSRecordNames.Of(id), true);
  }

  private static func Options(baseId: TweakDBID, base: String, iconic: Bool) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let seen: array<String>;
    let seenRecords: array<TweakDBID>;
    let resource: String = SSInventoryVariants.Resource(baseId);
    let variant: String;
    let parent: String;
    let parentId: TweakDBID;
    let tag: String;
    let matches: Bool;
    if (!StrBeginsWith(base, "Items.Preset_") && !SSNativeWeapons.IsKnown(baseId)) || StrLen(resource) == 0 || !IsDefined(TweakDBInterface.GetRecord(baseId)) { return result; };
    if iconic && !SSInventoryVariants.IsIconic(baseId) { return result; };
    if !iconic && SSInventoryVariants.IsIconic(baseId) { return result; };
    let looks = SSRecordNames.ShippedLooks();
    let count = ArraySize(looks);
    if count < 0 || count > 20000 { return result; };
    for v in looks {
      variant = NameToString(v);
      if (iconic && StrBeginsWith(variant, "Items.SCPI_Preset_")) || (!iconic && StrBeginsWith(variant, "Items.SCP_Preset_")) {
        parent = SSRecordNames.Parent(variant);
        parentId = TDBID.Create(parent);
        matches = iconic ? Equals(parent, base) : StrBeginsWith(base, "Items.Preset_") && !SSInventoryVariants.IsIconic(parentId)
          && Equals(SSInventoryVariants.Resource(parentId), resource) && Equals(SSInventoryVariants.Line(parent), SSInventoryVariants.Line(base));
        tag = SSInventoryVariants.Tag(variant);
        if matches && StrLen(tag) > 0 && !ArrayContains(seen, tag) && IsDefined(TweakDBInterface.GetRecord(TDBID.Create(variant))) {
          ArrayPush(result, SSVariantOption.Create(variant, StrReplace(tag, "_", " ")));
          ArrayPush(seen, tag);
          ArrayPush(seenRecords, TDBID.Create(variant));
        };
      };
    };
    let native = SSInventoryVariants.NativeOptions(baseId, resource, seenRecords);
    for option in native {
      if ArraySize(result) < 128 { ArrayPush(result, option); };
    };
    return result;
  }

  // Scope appearances are a fixed, small catalogue. Resolve the physical
  // model, not the exact loot record, so e.g. sniper_01_Legendary and other
  // vanilla suffixed variants don't end up with an empty list.
  public static func ScopeCandidates(base: String) -> array<String> {
    let result: array<String>;
    let models: array<String> = [
      "long_01", "long_02", "long_03", "long_04", "long_05", "long_06",
      "short_01", "short_02", "short_03", "short_04", "short_05", "short_06", "short_07",
      "sniper_01", "sniper_02", "sniper_03"
    ];
    let prefix: String;
    let tags: array<String>;
    let tier5: Bool;
    if !StrBeginsWith(base, "Items.w_att_scope_") { return result; };
    for model in models {
      prefix = "Items.w_att_scope_" + model;
      if Equals(base, prefix) || StrBeginsWith(base, prefix + "_") {
        // The lowercase _legendary records are the six real stronger models.
        // Uppercase _Legendary is a vanilla loot/quality variant, not that record.
        tier5 = Equals(base, prefix + "_legendary") && (
          Equals(model, "long_04") || Equals(model, "long_05") ||
          Equals(model, "short_06") || Equals(model, "short_07") ||
          Equals(model, "sniper_01") || Equals(model, "sniper_03")
        );
        prefix = "Items.SCP_w_att_scope_" + model + (tier5 ? "_legendary" : "") + "__";
        tags = ["default", "military1", "military2", "neon1", "neon2", "pimp1", "pimp2"];
        if Equals(model, "short_06") {
          tags = ["default", "neon1", "neon2", "neon3"];
        } else {
          if Equals(model, "short_03") { ArrayPush(tags, "frank"); };
          if Equals(model, "sniper_01") {
            ArrayPush(tags, "breakthrough");
            ArrayPush(tags, "buck");
            ArrayPush(tags, "panam");
            ArrayPush(tags, "reed");
          };
        };
        for tag in tags {
          ArrayPush(result, prefix + tag);
        };
        // Keep the exact original model/tier and add only declared custom
        // records whose assets were generated by the optional scope pack.
        let customPrefix = "Items.SSS_w_att_scope_" + model + (tier5 ? "_legendary" : "") + "__";
        let custom = SSRecordNames.CustomScopeLooks();
        if ArraySize(custom) <= 2048 {
          for value in custom {
            let name = NameToString(value);
            if (StrBeginsWith(name, customPrefix + "sss_custom_") || StrBeginsWith(name, customPrefix + "scp_custom_")) && !ArrayContains(result, name)
              && IsDefined(TweakDBInterface.GetRecord(TDBID.Create(name))) {
              ArrayPush(result, name);
            };
          };
        };
        return result;
      };
    };
    return result;
  }

  public static func GetScopeVariants(base: String) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let variants = SSInventoryVariants.ScopeCandidates(base);
    let count = ArraySize(variants);
    if count < 0 || count > 64 { return result; };
    for variant in variants {
      if IsDefined(TweakDBInterface.GetRecord(TDBID.Create(variant))) {
        let tag = SSInventoryVariants.Tag(variant);
        let label = tag;
        if StrBeginsWith(tag, "sss_custom_") || StrBeginsWith(tag, "scp_custom_") {
          label = StrReplace(StrMid(tag, StrLen("sss_custom_"), StrLen(tag) - StrLen("sss_custom_")), "_", " ");
        };
        ArrayPush(result, SSVariantOption.Create(variant, label));
      };
    };
    return result;
  }
}
