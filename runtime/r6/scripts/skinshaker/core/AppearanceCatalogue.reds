// Shared appearance records remain Items.SCP_* / Items.SCPI_*.
// Everything that executes or persists belongs to Skin Shaker.
public class SSVariantOption extends IScriptable {
  public let id: String;
  public let label: String;
  public static func Create(id: String, label: String) -> ref<SSVariantOption> {
    let v = new SSVariantOption();
    v.id = id;
    v.label = label;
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

  public static func Key(id: TweakDBID) -> Uint64 {
    return TDBID.ToNumber(id) & 1099511627775ul;
  }

  // Only accept exact original parents of the cosmetic resource records.
  public static func Parent(name: String) -> String {
    let start: Int32;
    let parts: array<String>;
    if StrBeginsWith(name, "Items.SCP_") {
      start = StrLen("Items.SCP_");
    } else {
      if !StrBeginsWith(name, "Items.SCPI_") { return ""; };
      start = StrLen("Items.SCPI_");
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

public abstract class SSInventoryVariants {
  private static func Resource(id: TweakDBID) -> String {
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

  public static func GetVariants(base: String) -> array<ref<SSVariantOption>> {
    let options = SSInventoryVariants.Options(base, false);
    return options;
  }

  public static func GetIconicVariants(base: String) -> array<ref<SSVariantOption>> {
    let options = SSInventoryVariants.Options(base, true);
    return options;
  }

  private static func Options(base: String, iconic: Bool) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let seen: array<String>;
    let baseId: TweakDBID = TDBID.Create(base);
    let resource: String = SSInventoryVariants.Resource(baseId);
    let variant: String;
    let parent: String;
    let parentId: TweakDBID;
    let tag: String;
    let matches: Bool;
    if !StrBeginsWith(base, "Items.Preset_") || StrLen(resource) == 0 || !IsDefined(TweakDBInterface.GetRecord(baseId)) { return result; };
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
        matches = iconic ? Equals(parent, base) : !SSInventoryVariants.IsIconic(parentId)
          && Equals(SSInventoryVariants.Resource(parentId), resource) && Equals(SSInventoryVariants.Line(parent), SSInventoryVariants.Line(base));
        tag = SSInventoryVariants.Tag(variant);
        if matches && StrLen(tag) > 0 && !ArrayContains(seen, tag) && IsDefined(TweakDBInterface.GetRecord(TDBID.Create(variant))) {
          ArrayPush(result, SSVariantOption.Create(variant, StrReplace(tag, "_", " ")));
          ArrayPush(seen, tag);
        };
      };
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
        return result;
      };
    };
    return result;
  }

  public static func GetScopeVariants(base: String) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let variants = SSInventoryVariants.ScopeCandidates(base);
    let count = ArraySize(variants);
    if count < 0 || count > 11 { return result; };
    for variant in variants {
      if IsDefined(TweakDBInterface.GetRecord(TDBID.Create(variant))) {
        ArrayPush(result, SSVariantOption.Create(variant, SSInventoryVariants.Tag(variant)));
      };
    };
    return result;
  }
}
