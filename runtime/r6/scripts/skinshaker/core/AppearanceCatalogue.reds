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
    return TweakDBInterface.GetCNameArray(t"SkinShaker.shippedLookNames");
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
    for value in SSRecordNames.ShippedLooks() {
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
    return ArrayContains(TweakDBInterface.GetCNameArray(id + t".tags"), n"IconicWeapon");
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
    return SSInventoryVariants.Options(base, false);
  }

  public static func GetIconicVariants(base: String) -> array<ref<SSVariantOption>> {
    return SSInventoryVariants.Options(base, true);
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
    for v in SSRecordNames.ShippedLooks() {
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

  public static func GetScopeVariants(base: String) -> array<ref<SSVariantOption>> {
    let result: array<ref<SSVariantOption>>;
    let variant: String;
    if !StrBeginsWith(base, "Items.w_att_scope_") { return result; };
    for v in SSRecordNames.ShippedLooks() {
      variant = NameToString(v);
      if Equals(SSRecordNames.Parent(variant), base) && IsDefined(TweakDBInterface.GetRecord(TDBID.Create(variant))) {
        ArrayPush(result, SSVariantOption.Create(variant, SSInventoryVariants.Tag(variant)));
      };
    };
    return result;
  }
}
