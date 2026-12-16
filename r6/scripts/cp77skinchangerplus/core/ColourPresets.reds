// 1.7.8-cwc-test1 (17 Nov 2026) - PREVIEW / WIP: the picker's COLOURS tab.
//
// Custom Weapon Colours (CWC, Nexus 37915) keeps saved colour presets (its CET presets.json) and lets other scripts read
// them through its public redscript class WFCPresets (Names(model), Load(name), LoadStyle(name), LoadFlags(name)), whose
// bodies its CET half fills in. Its author agreed (Nexus PM, 16-17 Nov) to SCP showing the saved presets in a Colours tab.
//
// Rules for this file (CWC's next build - decals + custom textures - changes its internals):
//   - CWC is found BY NAME at runtime (Codeware Reflection). SCP compiles and runs exactly the same without it; any
//     missing class / function / empty answer just means "no Colours tab".
//   - 1.7.9-test7: APPLY paints the gun through CWC's own public functions, in CWC's own order (Lua cwc_paint.lua,
//     Embattledraven's OK being asked; he OK'd SCP moving his rows). Without them (CanApply false) this stays read only:
//     (was: READ ONLY. SCP never applies a preset or writes anything of CWC's. A preset cell only says where to apply it
//     (CWC's FINISH editor). Do NOT call CWC internals to apply - wait for its decals build and agree an entry point.)
//   - The gun's CWC model name comes from CWC's own WFCModelResolver.Model (the name it files presets under); if that is
//     missing, the gun record's appearance resource name (which CWC uses for most guns) is tried.

public class SCPColourPreset extends IScriptable {
  public let name: String;
  public let style: String;            // CWC's base style: "Default", "Military1", "Neon2"...
  public let colors: array<Float>;     // r, g, b per used colour slot
  public let material: String;         // 1.7.9-test5: "gold" / "metal" when a slot uses one of CWC's metal materials, else ""
}

public abstract class SCPColourPresets {
  public static func Available() -> Bool {
    let cls: ref<ReflectionClass> = Reflection.GetClass(n"WFCPresets");
    return IsDefined(cls) && IsDefined(cls.GetFunction(n"Names")) && IsDefined(cls.GetFunction(n"Load"));
  }

  // 1.7.9-test7: can SCP APPLY a preset? CWC's own apply steps (cwc_paint.lua) need these classes - all public.
  public static func CanApply() -> Bool {
    return SCPColourPresets.Available() && IsDefined(Reflection.GetClass(n"WFCPrototype"))
      && IsDefined(Reflection.GetClass(n"AchillesFinishPrototype")) && IsDefined(Reflection.GetClass(n"WFCPresetAttachment"))
      && IsDefined(Reflection.GetClass(n"WFCWeaponStore"));
  }

  // The presets CWC has saved for this gun's model ([] when CWC, its CET half, or any preset is missing).
  public static func ForGun(itemID: ItemID, recordId: String) -> array<ref<SCPColourPreset>> {
    let result: array<ref<SCPColourPreset>>;
    let cls: ref<ReflectionClass>;
    let storage: ref<IScriptable>;
    let models: array<String>;
    let names: array<String>;
    let model: String;
    if !SCPColourPresets.Available() {
      return result;
    }
    cls = Reflection.GetClass(n"WFCPresets");
    storage = cls.MakeHandle() as IScriptable;
    if !IsDefined(storage) {
      SCPExtras.Log("Colours tab: WFCPresets found but could not be made");
      return result;
    }
    models = SCPColourPresets.ModelsFor(itemID, recordId);
    for m in models {
      if ArraySize(names) == 0 && StrLen(m) > 0 {
        names = FromVariant<array<String>>(SCPColourPresets.CallOne(cls, storage, n"Names", ToVariant(m)));
        model = m;
      }
    }
    for name in names {
      let preset: ref<SCPColourPreset> = new SCPColourPreset();
      let values: array<Float> = FromVariant<array<Float>>(SCPColourPresets.CallOne(cls, storage, n"Load", ToVariant(name)));
      let flags: array<Float> = FromVariant<array<Float>>(SCPColourPresets.CallOne(cls, storage, n"LoadFlags", ToVariant(name)));
      let i: Int32 = 0;
      preset.name = name;
      preset.style = FromVariant<String>(SCPColourPresets.CallOne(cls, storage, n"LoadStyle", ToVariant(name)));
      preset.material = SCPColourPresets.MaterialKind(FromVariant<array<Int32>>(SCPColourPresets.CallOne(cls, storage, n"LoadSurfaces", ToVariant(name))));
      // flags[i] == 1 marks a colour slot the preset sets; without a matching flag list every slot is shown
      while (i + 1) * 3 <= ArraySize(values) {
        if ArraySize(flags) * 3 != ArraySize(values) || flags[i] == 1.0 {
          ArrayPush(preset.colors, values[i * 3]);
          ArrayPush(preset.colors, values[i * 3 + 1]);
          ArrayPush(preset.colors, values[i * 3 + 2]);
        }
        i += 1;
      }
      ArrayPush(result, preset);
    }
    SCPExtras.Log("Colours tab: model " + model + " (tried " + ToString(ArraySize(models)) + "), " + ToString(ArraySize(result)) + " CWC presets");
    return result;
  }

  // CWC's model name for the gun - the name its presets are filed under (presets.json "model", e.g.
  // "w_rifle_precision_rostovic_kolac"). 1.7.9-test4: test3 only ever asked with the record's appearance resource
  // ("Preset_Kolac_Default" - log "tried 1"), because the call to CWC's WFCModelResolver.Model gave nothing back, so
  // Gary's gold Kolac preset was never found. Now every way to the name is tried, in CWC's own order, and logged:
  //   1. WFCModelResolver.Model(itemData)                  (CWC's answer)
  //   2. WFCModelResolver.AppearanceModel(appearance res.) (CWC's table, the step Model itself takes first)
  //   3. the item's own name, gameItemData.GetName()       (what CWC's Model falls back to)
  //   4. the record's appearance resource name             (the test3 fallback)
  private static func ModelsFor(itemID: ItemID, recordId: String) -> array<String> {
    let models: array<String>;
    let resolver: ref<ReflectionClass> = Reflection.GetClass(n"WFCModelResolver");
    let player: ref<GameObject> = GetPlayer(GetGameInstance());
    let data: ref<gameItemData>;
    let rec: ref<Item_Record> = TweakDBInterface.GetItemRecord(TDBID.Create(recordId));
    let appearance: CName = n"";
    let seen: array<String>;
    let note: String = "Colours tab models for " + recordId + ":";
    if IsDefined(rec) {
      appearance = rec.AppearanceResourceName();
    }
    if IsDefined(player) && ItemID.IsValid(itemID) {
      data = GameInstance.GetTransactionSystem(GetGameInstance()).GetItemData(player, itemID);
    }
    // 1.7.9-test9: CWC's OWN model name, from CWC's WFCModelResolver.Model called on the CET side (SCPCwcBridge.Model
    // below - Codeware reflection cannot see CWC's static functions: "(no function)" in test4-8, so a katana preset,
    // filed under "w_katana_common", was never found by the item name "w_melee_katana"). First in line: the same name
    // CWC's own editor files presets under, and the one APPLY / the paint move use (WFCPrototype.ForItem).
    let bridge: ref<SCPCwcBridge> = SCPCwcBridge.Get();
    if IsDefined(bridge) && ItemID.IsValid(itemID) {
      note += " CET Model=" + SCPColourPresets.Seen(seen, bridge.Model(itemID));
    } else {
      note += " CET Model=no bridge";
    }
    if IsDefined(resolver) {
      if IsDefined(data) {
        note += " Model=" + SCPColourPresets.Seen(seen, SCPColourPresets.StaticName(resolver, n"Model", n"Model;gameItemData", ToVariant(data)));
      } else {
        note += " Model=no item data";
      }
      if NotEquals(appearance, n"") {
        note += " AppearanceModel=" + SCPColourPresets.Seen(seen, SCPColourPresets.StaticName(resolver, n"AppearanceModel", n"AppearanceModel;CName", ToVariant(appearance)));
      }
    } else {
      note += " no WFCModelResolver";
    }
    if IsDefined(data) {
      note += " itemName=" + SCPColourPresets.Seen(seen, NameToString(data.GetName()));
    }
    note += " appearance=" + SCPColourPresets.Seen(seen, NameToString(appearance));
    for m in seen {
      if StrLen(m) > 0 && !Equals(m, "None") && !StrBeginsWith(m, "(") && !ArrayContains(models, m) {
        ArrayPush(models, m);
      }
    }
    SCPExtras.Log(note);
    return models;
  }

  // Notes a model name seen (kept in order; ModelsFor drops empty / "None" / "(...)" ones); returns it for the log line.
  private static func Seen(out seen: array<String>, name: String) -> String {
    ArrayPush(seen, name);
    return StrLen(name) > 0 ? name : "(empty)";
  }

  // Calls one of CWC's static functions with one argument. test4 measured that Codeware's GetStaticFunction(name)
  // finds neither "Model" nor "Model;gameItemData" on CWC 0.1.107 (log "(no function)") although both exist, so the
  // class's static functions are walked and matched by short name or by a full name starting "<name>;".
  // The names seen are logged once per game session (SCPPickerTabMemory) so a later CWC rename shows up in extras.txt.
  private static func StaticName(cls: ref<ReflectionClass>, shortName: CName, fullName: CName, arg: Variant) -> String {
    let ok: Bool = false;
    let result: Variant = SCPColourPresets.CallStatic(cls, shortName, fullName, arg, ok);
    if !ok {
      return SCPColourPresets.IsMissing(cls, shortName, fullName) ? "(no function)" : "(call failed)";
    }
    return NameToString(FromVariant<CName>(result));
  }

  private static func IsMissing(cls: ref<ReflectionClass>, shortName: CName, fullName: CName) -> Bool {
    return !IsDefined(SCPColourPresets.FindStatic(cls, shortName, fullName));
  }

  // "gold" / "metal" / "" from the preset's material ids, named by CWC's own registry (WFCMaterialRegistry.Key(id),
  // e.g. "cwc.core.native_gold98"). Read only.
  private static func MaterialKind(ids: array<Int32>) -> String {
    let registry: ref<ReflectionClass> = Reflection.GetClass(n"WFCMaterialRegistry");
    let kind: String = "";
    let key: String;
    let ok: Bool;
    if !IsDefined(registry) {
      return kind;
    }
    for id in ids {
      if id > 0 && !Equals(kind, "gold") {
        ok = false;
        key = StrLower(FromVariant<String>(SCPColourPresets.CallStatic(registry, n"Key", n"Key;Int32", ToVariant(id), ok)));
        if ok && StrContains(key, "gold") {
          kind = "gold";
        } else {
          if ok && (StrContains(key, "chrome") || StrContains(key, "steel") || StrContains(key, "metal") || StrContains(key, "silver")
              || StrContains(key, "brass") || StrContains(key, "copper") || StrContains(key, "alumin") || StrContains(key, "titan")
              || StrContains(key, "bronze") || StrContains(key, "iron")) {
            kind = "metal";
          }
        }
      }
    }
    return kind;
  }

  private static func FindStatic(cls: ref<ReflectionClass>, shortName: CName, fullName: CName) -> ref<ReflectionStaticFunc> {
    let fn: ref<ReflectionStaticFunc> = cls.GetStaticFunction(shortName);
    let short: String = NameToString(shortName);
    if IsDefined(fn) {
      return fn;
    }
    for f in cls.GetStaticFunctions() {
      if !IsDefined(fn) && (Equals(f.GetName(), shortName) || Equals(f.GetFullName(), fullName)
          || StrBeginsWith(NameToString(f.GetFullName()), short + ";") || StrBeginsWith(NameToString(f.GetName()), short + ";")) {
        fn = f;
      }
    }
    return fn;
  }

  private static func CallStatic(cls: ref<ReflectionClass>, shortName: CName, fullName: CName, arg: Variant, out ok: Bool) -> Variant {
    let fn: ref<ReflectionStaticFunc> = SCPColourPresets.FindStatic(cls, shortName, fullName);
    let args: array<Variant>;
    let none: Variant;
    let seen: String = "";
    let memory: ref<SCPPickerTabMemory> = SCPPickerTabMemory.Get();
    ok = false;
    if IsDefined(memory) && memory.FirstStaticNamesLog() {
      for f in cls.GetStaticFunctions() {
        seen += " " + NameToString(f.GetName()) + "/" + NameToString(f.GetFullName());
      }
      SCPExtras.Log("Colours tab: CWC " + NameToString(cls.GetName()) + " static functions:" + seen);
    }
    if !IsDefined(fn) {
      return none;
    }
    ArrayPush(args, arg);
    return fn.Call(args, ok);
  }

  private static func CallOne(cls: ref<ReflectionClass>, storage: ref<IScriptable>, fnName: CName, arg: Variant) -> Variant {
    let fn: ref<ReflectionMemberFunc> = cls.GetFunction(fnName);
    let args: array<Variant>;
    let none: Variant;
    if !IsDefined(fn) {
      return none;
    }
    ArrayPush(args, arg);
    return fn.Call(storage, args);
  }
}

// 1.7.9-test9: answers filled in by our CET half (cwc_paint.lua register_overrides), the way CWC's own WFCPresets gets
// its bodies from CWC's CET half. Without CET / CWC the stub answers "" and the other routes are tried.
public class SCPCwcBridge extends ScriptableService {
  public static func Get() -> ref<SCPCwcBridge> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPCwcBridge") as SCPCwcBridge;
  }

  // CWC's model name for this item (WFCModelResolver.Model), "" when unknown.
  public func Model(itemID: ItemID) -> String {
    return "";
  }
}

// The picker's last tab per gun model (1.7.8-cwc-test1), for this game session only (not saved).
public class SCPPickerTabMemory extends ScriptableService {
  private let m_guns: array<String>;
  private let m_tabs: array<String>;
  private let m_staticNamesLogged: Bool;

  // True once per game session: the COLOURS tab logs the CWC resolver's static function names only the first time.
  public func FirstStaticNamesLog() -> Bool {
    if this.m_staticNamesLogged {
      return false;
    }
    this.m_staticNamesLogged = true;
    return true;
  }

  public static func Get() -> ref<SCPPickerTabMemory> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPPickerTabMemory") as SCPPickerTabMemory;
  }

  public func Remember(gun: String, tab: String) -> Void {
    let i: Int32 = 0;
    while i < ArraySize(this.m_guns) {
      if Equals(this.m_guns[i], gun) {
        this.m_tabs[i] = tab;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_guns, gun);
    ArrayPush(this.m_tabs, tab);
  }

  public func Recall(gun: String) -> String {
    let i: Int32 = 0;
    while i < ArraySize(this.m_guns) {
      if Equals(this.m_guns[i], gun) {
        return this.m_tabs[i];
      }
      i += 1;
    }
    return "";
  }
}
