// Save only scalar descriptors; resource tokens and typed CRUIDs are rebuilt
// on each session. Version changes invalidate old reconstruction recipes.
public class SSStoredWeaponMesh extends IScriptable {
  public persistent let componentName: CName;
  public persistent let meshHash: Uint64;
  public persistent let meshLook: CName;
  public persistent let nameBytes: array<Uint8>;
  public persistent let lookBytes: array<Uint8>;
}

public class SSStoredWeaponDecal extends IScriptable {
  public persistent let componentName: CName;
  public persistent let meshHash: Uint64;
  public persistent let meshLook: CName;
  public persistent let componentHash: Uint64;
  public persistent let appearanceHash: Uint64;
  public persistent let appearanceName: CName;
  public persistent let chunkMask: Uint64;
  public persistent let skinBind: CName;
  public persistent let parentBind: CName;
  // Default false preserves the original Appearance-mode recipes in existing saves.
  public persistent let alwaysVisible: Bool;
  public persistent let marker: CName;
  public persistent let nameBytes: array<Uint8>;
}

public class SSStoredWeaponFinish extends IScriptable {
  public persistent let version: Int32;
  public persistent let item: ItemID;
  public persistent let variant: TweakDBID;
  public persistent let mapBytes: array<Uint8>;
  public persistent let geometry: array<ref<SSStoredWeaponMesh>>;
  public persistent let decals: array<ref<SSStoredWeaponDecal>>;
}

public class SSStoredWeaponResources extends IScriptable {
  public let recipe: ref<SSStoredWeaponDecal>;
  public let mesh: ref<ResourceToken>;
  public let appearance: ref<ResourceToken>;
  public let attempts: Int32;
}

// Cosmetic weapon preferences keyed by the original full weapon ItemID.
// Separate from scope preferences so moving an attachment does not change the gun.
// No new item record is installed.
public class SSRuntimeWeaponSystem extends ScriptableSystem {
  private persistent let m_weapons: array<ItemID>;
  private persistent let m_looks: array<CName>;
  private persistent let m_variants: array<TweakDBID>;

  // Explicit one-item persistence experiment; never populated by normal play.
  private persistent let m_dexProbeStored: Bool;
  private persistent let m_dexProbeItem: ItemID;
  // Diagnostic control: only the CRUID persistence flag is disabled. Do not
  // use this build to test whether a save can restore the component ID.
  private let m_dexProbeID: CRUID;
  // A bounded session cache of engine-resolved component appearances.
  // Never contains entities, resource handles or inventory objects.
  private let m_resolvedVariants: array<TweakDBID>;
  private let m_resolvedMaps: array<String>;
  private persistent let m_equippedFinishes: array<ref<SSStoredWeaponFinish>>;
  private let m_restorePlans: array<ref<SSStoredWeaponFinish>>;
  private let m_restoreResources: array<ref<SSStoredWeaponResources>>;
  private let m_restoreExtract: ref<CallbackSystemHandler>;
  private let m_restoreAttach: ref<CallbackSystemHandler>;
  private let m_restored: Bool;
  private let m_luaSessionClaimed: Bool;

  // Non-persistent handshake: Lua can survive a quickload, this system cannot.
  public func ClaimRuntimeSession() -> Bool {
    if this.m_luaSessionClaimed { return false; };
    this.m_luaSessionClaimed = true;
    return true;
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.RestoreEquippedFinishes();
  }

  private func OnDetach() -> Void {
    this.StopSavedAssembly();
  }

  public func SavedFinishCount() -> Int32 { return ArraySize(this.m_equippedFinishes); }
  public func SavedRestoreCount() -> Int32 { return ArraySize(this.m_restorePlans); }

  public func SavedFinish(item: ItemID) -> ref<SSStoredWeaponFinish> {
    let finish: ref<SSStoredWeaponFinish>;
    for finish in this.m_equippedFinishes {
      if IsDefined(finish) && finish.version == 1 && this.SameInstance(item, finish.item) && this.Variant(item) == finish.variant {
        return finish;
      };
    };
    return null;
  }

  public func SavedVariant(variant: TweakDBID) -> ref<SSStoredWeaponFinish> {
    let finish: ref<SSStoredWeaponFinish>;
    for finish in this.m_equippedFinishes {
      if IsDefined(finish) && finish.version == 1 && finish.variant == variant && this.Variant(finish.item) == variant {
        return finish;
      };
    };
    return null;
  }

  public func StoreEquippedFinish(finish: ref<SSStoredWeaponFinish>) -> Bool {
    if !IsDefined(finish) || finish.version != 1 || !ItemID.IsValid(finish.item) || !TDBID.IsValid(finish.variant) || this.Variant(finish.item) != finish.variant || ArraySize(finish.mapBytes) == 0 || ArraySize(finish.mapBytes) > 65536 || ArraySize(finish.geometry) == 0 || ArraySize(finish.geometry) > 128 || ArraySize(finish.decals) > 8 { return false; };
    this.DropEquippedFinish(finish.item);
    if ArraySize(this.m_equippedFinishes) >= 3 { return false; };
    ArrayPush(this.m_equippedFinishes, finish);
    return true;
  }

  public func PruneEquippedFinishes(items: array<ItemID>) -> Void {
    let i = ArraySize(this.m_equippedFinishes) - 1;
    let item: ItemID;
    let found: Bool;
    while i >= 0 {
      found = false;
      if IsDefined(this.m_equippedFinishes[i]) {
        for item in items {
          if this.SameInstance(item, this.m_equippedFinishes[i].item) { found = true; };
        };
        if !found { this.ReleaseSavedAssembly(this.m_equippedFinishes[i].item); };
      };
      if !found { ArrayErase(this.m_equippedFinishes, i); };
      i -= 1;
    };
  }

  private func DropEquippedFinish(item: ItemID) -> Void {
    let i = ArraySize(this.m_equippedFinishes) - 1;
    while i >= 0 {
      if !IsDefined(this.m_equippedFinishes[i]) || this.SameInstance(item, this.m_equippedFinishes[i].item) { ArrayErase(this.m_equippedFinishes, i); };
      i -= 1;
    };
    this.ReleaseSavedAssembly(item);
  }

  // Accept the exact class/binding/transform shape from the successful
  // extraction experiment. Other shapes stay on the preview fallback.
  public func SavedDecalRejection(mesh: ref<entSkinnedMeshComponent>, hash: Uint64, appHash: Uint64) -> String {
    if !IsDefined(mesh) { return "mesh undefined"; };
    if hash == Cast<Uint64>(0u) { return "mesh resource hash zero"; };
    if appHash == Cast<Uint64>(0u) { return "appearance resource hash zero"; };
    if CRUIDToHash(mesh.id) == Cast<Uint64>(0u) { return "component CRUID zero"; };
    if !mesh.isEnabled { return "component disabled"; };
    if !Equals(mesh.LODMode, entMeshComponentLODMode.Appearance) && !Equals(mesh.LODMode, entMeshComponentLODMode.AlwaysVisible) { return "unsupported LODMode (not Appearance or AlwaysVisible)"; };
    let skin = mesh.skinning as entSkinningBinding;
    let parent = mesh.parentTransform as entHardTransformBinding;
    if !IsDefined(skin) { return "skinning binding missing or wrong type"; };
    if !IsDefined(parent) { return "parent binding missing or wrong type"; };
    if !skin.enabled { return "skinning binding disabled"; };
    if !parent.enabled { return "parent binding disabled"; };
    if !Equals(parent.slotName, n"None") && !Equals(parent.slotName, n"") { return "parent slot: " + NameToString(parent.slotName); };
    let baseline = new entSkinnedMeshComponent();
    if !Equals(mesh.localTransform, baseline.localTransform) { return "non-default local transform"; };
    return "";
  }

  public func CaptureSavedDecal(mesh: ref<entSkinnedMeshComponent>, hash: Uint64, appHash: Uint64) -> ref<SSStoredWeaponDecal> {
    if StrLen(this.SavedDecalRejection(mesh, hash, appHash)) > 0 { return null; };
    let skin = mesh.skinning as entSkinningBinding;
    let parent = mesh.parentTransform as entHardTransformBinding;
    let recipe = new SSStoredWeaponDecal();
    recipe.componentName = mesh.GetName();
    recipe.meshHash = hash;
    recipe.meshLook = mesh.meshAppearance;
    recipe.componentHash = CRUIDToHash(mesh.id);
    recipe.appearanceHash = appHash;
    recipe.appearanceName = mesh.appearanceName;
    recipe.chunkMask = mesh.chunkMask;
    recipe.skinBind = skin.bindName;
    recipe.parentBind = parent.bindName;
    recipe.alwaysVisible = Equals(mesh.LODMode, entMeshComponentLODMode.AlwaysVisible);
    return recipe;
  }

  public func StopSavedAssembly() -> Void {
    if IsDefined(this.m_restoreExtract) { this.m_restoreExtract.Unregister(); };
    if IsDefined(this.m_restoreAttach) { this.m_restoreAttach.Unregister(); };
    this.m_restoreExtract = null;
    this.m_restoreAttach = null;
    ArrayClear(this.m_restorePlans);
    ArrayClear(this.m_restoreResources);
  }

  // Both a freshly selected finish and a loaded save use the same
  // request-scoped extraction plan. Keep existing plans for other items.
  private func EnsureSavedCallbacks() -> Bool {
    if IsDefined(this.m_restoreExtract) && this.m_restoreExtract.IsRegistered() && IsDefined(this.m_restoreAttach) && this.m_restoreAttach.IsRegistered() { return true; };
    let callbacks = GameInstance.GetCallbackSystem();
    if !IsDefined(callbacks) { return false; };
    if IsDefined(this.m_restoreExtract) { this.m_restoreExtract.Unregister(); };
    if IsDefined(this.m_restoreAttach) { this.m_restoreAttach.Unregister(); };
    this.m_restoreExtract = callbacks.RegisterCallback(n"Entity/Extract", this, n"OnSavedExtract");
    this.m_restoreAttach = callbacks.RegisterCallback(n"Entity/AfterAttach", this, n"OnSavedAttach").AddTarget(EntityTarget.Type(n"WeaponObject"));
    return IsDefined(this.m_restoreExtract) && this.m_restoreExtract.IsRegistered() && IsDefined(this.m_restoreAttach) && this.m_restoreAttach.IsRegistered();
  }

  private func ArmStoredFinish(finish: ref<SSStoredWeaponFinish>) -> Bool {
    if !IsDefined(finish) || finish.version != 1 || ArraySize(finish.mapBytes) == 0 || ArraySize(finish.mapBytes) > 65536 || ArraySize(finish.decals) > 8 || ArraySize(finish.geometry) > 128 || !TDBID.IsValid(finish.variant) || this.Variant(finish.item) != finish.variant || !IsDefined(TweakDBInterface.GetRecord(finish.variant)) { return false; };
    this.ReleaseSavedAssembly(finish.item);
    if ArraySize(this.m_restorePlans) >= 3 { return false; };
    let depot = GameInstance.GetResourceDepot();
    if ArraySize(finish.decals) > 0 && (!IsDefined(depot) || !this.EnsureSavedCallbacks()) { return false; };
    let recipe: ref<SSStoredWeaponDecal>;
    let resources: ref<SSStoredWeaponResources>;
    ArrayPush(this.m_restorePlans, finish);
    for recipe in finish.decals {
      if !IsDefined(recipe) || recipe.componentHash == Cast<Uint64>(0u) || recipe.meshHash == Cast<Uint64>(0u) || recipe.appearanceHash == Cast<Uint64>(0u) {
        this.ReleaseSavedAssembly(finish.item);
        return false;
      };
      resources = new SSStoredWeaponResources();
      resources.recipe = recipe;
      resources.mesh = depot.LoadResource(ResRef.FromHash(recipe.meshHash));
      resources.appearance = depot.LoadResource(ResRef.FromHash(recipe.appearanceHash));
      if !IsDefined(resources.mesh) || !IsDefined(resources.appearance) {
        this.ReleaseSavedAssembly(finish.item);
        return false;
      };
      ArrayPush(this.m_restoreResources, resources);
    };
    return true;
  }

  public func ArmSavedAssembly(item: ItemID) -> Bool {
    let finish = this.SavedFinish(item);
    return IsDefined(finish) && this.ArmStoredFinish(finish);
  }

  public func RestoreEquippedFinishes() -> Void {
    if this.m_restored { return; };
    let callbacks = GameInstance.GetCallbackSystem();
    if !IsDefined(callbacks) { return; };
    this.m_restored = true;
    this.StopSavedAssembly();
    let finish: ref<SSStoredWeaponFinish>;
    for finish in this.m_equippedFinishes { this.ArmStoredFinish(finish); };
  }

  public func IsSavedAssembly(item: ItemID) -> Bool {
    let finish: ref<SSStoredWeaponFinish>;
    for finish in this.m_restorePlans {
      if this.SameInstance(item, finish.item) && this.Variant(item) == finish.variant { return true; };
    };
    return false;
  }

  public func SavedAssemblyReady(item: ItemID) -> Bool {
    if !this.IsSavedAssembly(item) || !IsDefined(this.m_restoreExtract) || !this.m_restoreExtract.IsRegistered() { return false; };
    let finish = this.SavedFinish(item);
    if !IsDefined(finish) || ArraySize(finish.decals) == 0 { return false; };
    let recipe: ref<SSStoredWeaponDecal>;
    let resource: ref<SSStoredWeaponResources>;
    let ready: Bool;
    for recipe in finish.decals {
      ready = false;
      for resource in this.m_restoreResources {
        if Equals(resource.recipe, recipe) && resource.attempts < 64 && IsDefined(resource.mesh) && resource.mesh.IsLoaded() && IsDefined(resource.appearance) && resource.appearance.IsLoaded() && !this.SavedRecipeAmbiguous(recipe) { ready = true; };
      };
      if !ready { return false; };
    };
    return true;
  }

  // A missed/late assembly may fall back to the existing resolver.
  public func ReleaseSavedAssembly(item: ItemID) -> Void {
    let i = ArraySize(this.m_restorePlans) - 1;
    let j: Int32;
    let recipe: ref<SSStoredWeaponDecal>;
    while i >= 0 {
      if this.SameInstance(item, this.m_restorePlans[i].item) {
        // Release only tokens belonging to this plan. Repeated selections
        // must not accumulate stale resources or disarm another weapon.
        for recipe in this.m_restorePlans[i].decals {
          j = ArraySize(this.m_restoreResources) - 1;
          while j >= 0 {
            if Equals(this.m_restoreResources[j].recipe, recipe) { ArrayErase(this.m_restoreResources, j); };
            j -= 1;
          };
        };
        ArrayErase(this.m_restorePlans, i);
      };
      i -= 1;
    };
  }

  private func SavedRecipeActive(recipe: ref<SSStoredWeaponDecal>) -> Bool {
    let finish: ref<SSStoredWeaponFinish>;
    let candidate: ref<SSStoredWeaponDecal>;
    for finish in this.m_restorePlans {
      if this.Variant(finish.item) == finish.variant {
        for candidate in finish.decals {
          if Equals(candidate, recipe) { return true; };
        };
      };
    };
    return false;
  }

  private func SavedRecipeAmbiguous(recipe: ref<SSStoredWeaponDecal>) -> Bool {
    let resource: ref<SSStoredWeaponResources>;
    for resource in this.m_restoreResources {
      let other = resource.recipe;
      if IsDefined(other) && this.SavedRecipeActive(other) && Equals(other.marker, recipe.marker) && Equals(other.componentName, recipe.componentName) && (other.componentHash != recipe.componentHash || other.meshHash != recipe.meshHash || other.appearanceHash != recipe.appearanceHash || other.chunkMask != recipe.chunkMask || ((other.alwaysVisible && !recipe.alwaysVisible) || (!other.alwaysVisible && recipe.alwaysVisible)) || !Equals(other.meshLook, recipe.meshLook) || !Equals(other.appearanceName, recipe.appearanceName) || !Equals(other.skinBind, recipe.skinBind) || !Equals(other.parentBind, recipe.parentBind)) {
        return true;
      };
    };
    return false;
  }

  private func AddSavedGroup(group: ref<EntityBuilderAppearanceWrapper>) -> Bool {
    if !IsDefined(group) { return false; };
    let added = false;
    let components = group.GetComponents();
    let resource: ref<SSStoredWeaponResources>;
    let c: ref<IComponent>;
    let marker: Bool;
    let exists: Bool;
    let mesh: ref<entSkinnedMeshComponent>;
    let skin: ref<entSkinningBinding>;
    let parent: ref<entHardTransformBinding>;
    for resource in this.m_restoreResources {
      let recipe = resource.recipe;
      if resource.attempts < 64 && this.SavedRecipeActive(recipe) && !this.SavedRecipeAmbiguous(recipe) && IsDefined(resource.mesh) && resource.mesh.IsLoaded() && IsDefined(resource.appearance) && resource.appearance.IsLoaded() {
        marker = false;
        exists = false;
        for c in components {
          if IsDefined(c) {
            if Equals(c.GetName(), recipe.marker) { marker = true; };
            if Equals(c.GetName(), recipe.componentName) { exists = true; };
          };
        };
        if marker && !exists {
          mesh = new entSkinnedMeshComponent();
          mesh.name = recipe.componentName;
          mesh.id = ToCRUID(recipe.componentHash);
          mesh.mesh *= ResRef.FromHash(recipe.meshHash);
          mesh.meshResource = resource.mesh.GetResource() as CMesh;
          mesh.appearancePath = resource.appearance.GetPath();
          mesh.appearanceName = recipe.appearanceName;
          mesh.meshAppearance = recipe.meshLook;
          mesh.chunkMask = recipe.chunkMask;
          mesh.LODMode = recipe.alwaysVisible ? entMeshComponentLODMode.AlwaysVisible : entMeshComponentLODMode.Appearance;
          mesh.isEnabled = false;
          skin = new entSkinningBinding();
          skin.bindName = recipe.skinBind;
          skin.enabled = true;
          mesh.skinning = skin;
          parent = new entHardTransformBinding();
          parent.bindName = recipe.parentBind;
          parent.enabled = true;
          mesh.parentTransform = parent;
          group.AddComponent(mesh);
          ArrayPush(components, mesh);
          resource.attempts += 1;
          added = true;
        };
      };
    };
    return added;
  }

  protected cb func OnSavedExtract(evt: ref<EntityBuilderEvent>) -> Void {
    let builder = evt.GetEntityBuilder();
    if !IsDefined(builder) { return; };
    if builder.HasCustomAppearances() {
      let group: ref<EntityBuilderAppearanceWrapper>;
      for group in builder.GetCustomAppearances() { if this.AddSavedGroup(group) { return; }; };
    };
    if builder.HasAppearance() { this.AddSavedGroup(builder.GetAppearance()); };
  }

  protected cb func OnSavedAttach(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) { return; };
    let finish: ref<SSStoredWeaponFinish>;
    let recipe: ref<SSStoredWeaponDecal>;
    let c: ref<IComponent>;
    for finish in this.m_restorePlans {
      if this.SameInstance(weapon.GetItemID(), finish.item) && this.Variant(finish.item) == finish.variant {
        for recipe in finish.decals {
          for c in weapon.GetComponents() {
            let decal = c as entSkinnedMeshComponent;
            if IsDefined(decal) && Equals(decal.GetName(), recipe.componentName) && CRUIDToHash(decal.id) == recipe.componentHash {
              c.Toggle(true);
              let resource: ref<SSStoredWeaponResources>;
              for resource in this.m_restoreResources {
                if Equals(resource.recipe, recipe) { resource.attempts = 0; };
              };
            };
          };
        };
      };
    };
  }


  public static func Get() -> ref<SSRuntimeWeaponSystem> {
    return GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"SSRuntimeWeaponSystem") as SSRuntimeWeaponSystem;
  }

  // Reassembled copies can compare unequal as full ItemID values despite
  // sharing the same record and combined inventory instance hash.
  private func SameInstance(a: ItemID, b: ItemID) -> Bool {
    return ItemID.IsValid(a) && ItemID.IsValid(b) && ItemID.GetTDBID(a) == ItemID.GetTDBID(b) && ItemID.GetCombinedHash(a) == ItemID.GetCombinedHash(b);
  }

  private func Find(id: ItemID) -> Int32 {
    let i: Int32 = ArraySize(this.m_weapons) - 1;
    while i >= 0 {
      if this.SameInstance(this.m_weapons[i], id) { return i; }
      i -= 1;
    };
    return -1;
  }

  public func HasPreferences() -> Bool {
    return ArraySize(this.m_weapons) > 0;
  }

  public func Remember(id: ItemID, look: CName, variant: TweakDBID) -> Bool {
    if !ItemID.IsValid(id) || Equals(look, n"") || !TDBID.IsValid(variant) {
      return false;
    };
    // Remove any duplicate historical entries for this exact instance.
    this.Forget(id);
    ArrayPush(this.m_weapons, id);
    ArrayPush(this.m_looks, look);
    ArrayPush(this.m_variants, variant);
    return true;
  }

  public func Variant(id: ItemID) -> TweakDBID {
    let i = this.Find(id);
    if i >= 0 { return this.m_variants[i]; };
    return t"";
  }

  public func Look(id: ItemID) -> CName {
    let i = this.Find(id);
    if i >= 0 && IsDefined(TweakDBInterface.GetRecord(this.m_variants[i])) {
      return this.m_looks[i];
    };
    return n"";
  }

  public func LookName(id: ItemID) -> String {
    let look = this.Look(id);
    return Equals(look, n"") ? "" : NameToString(look);
  }

  public func VariantName(id: ItemID) -> String {
    return SSRecordNames.Of(this.Variant(id));
  }

  public func StoreDexProbeID(item: ItemID, componentID: CRUID) -> Bool {
    let i = this.Find(item);
    if i < 0 { return false; };
    if this.m_variants[i] != t"Items.SCP_Preset_Liberty_Default__dex" { return false; };
    this.m_dexProbeItem = this.m_weapons[i];
    this.m_dexProbeID = componentID;
    this.m_dexProbeStored = true;
    return true;
  }

  public func HasDexProbeID(item: ItemID) -> Bool {
    return this.m_dexProbeStored && this.SameInstance(this.m_dexProbeItem, item) && this.Variant(item) == t"Items.SCP_Preset_Liberty_Default__dex";
  }

  public func ApplyDexProbeID(item: ItemID, assembler: ref<SSWeaponDecalAssembler>) -> Bool {
    if !this.HasDexProbeID(item) || !IsDefined(assembler) { return false; };
    return assembler.SetFreshDexID(this.m_dexProbeID);
  }

  public func ClearDexProbeID() -> Void {
    // The validity bit gates the fixed-size probe. No default CRUID local.
    this.m_dexProbeStored = false;
  }

  public func ResolvedMap(variant: TweakDBID) -> String {
    let i: Int32 = 0;
    while i < ArraySize(this.m_resolvedVariants) {
      if this.m_resolvedVariants[i] == variant { return this.m_resolvedMaps[i]; };
      i += 1;
    };
    return "";
  }

  public func StoreResolvedMap(variant: TweakDBID, map: String) -> Bool {
    if !TDBID.IsValid(variant) || StrLen(map) == 0 || StrLen(map) > 65536 { return false; };
    let i: Int32 = 0;
    while i < ArraySize(this.m_resolvedVariants) {
      if this.m_resolvedVariants[i] == variant {
        this.m_resolvedMaps[i] = map;
        return true;
      };
      i += 1;
    };
    if ArraySize(this.m_resolvedVariants) >= 128 {
      ArrayErase(this.m_resolvedVariants, 0);
      ArrayErase(this.m_resolvedMaps, 0);
    };
    ArrayPush(this.m_resolvedVariants, variant);
    ArrayPush(this.m_resolvedMaps, map);
    return true;
  }

  public func Forget(id: ItemID) -> Void {
    this.DropEquippedFinish(id);
    if this.m_dexProbeStored && this.SameInstance(this.m_dexProbeItem, id) { this.ClearDexProbeID(); };
    let i = this.Find(id);
    while i >= 0 {
      ArrayErase(this.m_weapons, i);
      ArrayErase(this.m_looks, i);
      ArrayErase(this.m_variants, i);
      i = this.Find(id);
    };
  }
}


// A separate capture service so the existing colour-preview diagnostic is not
// repurposed or disarmed by the runtime resolver.
public class SSWeaponResolverProbe extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_record: TweakDBID;
  private let m_seen: array<wref<WeaponObject>>;

  public func Arm(id: ItemID) -> Bool {
    this.Disarm();
    if !ItemID.IsValid(id) { return false; };
    this.m_record = ItemID.GetTDBID(id);
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/AfterAttach", this, n"OnEntityAttached")
      .AddTarget(EntityTarget.Type(n"WeaponObject"));
    return IsDefined(this.m_handler) && this.m_handler.IsRegistered();
  }

  public func Disarm() -> Void {
    if IsDefined(this.m_handler) {
      this.m_handler.Unregister();
      this.m_handler = null;
    };
    ArrayClear(this.m_seen);
  }

  protected cb func OnEntityAttached(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if IsDefined(weapon) && ItemID.GetTDBID(weapon.GetItemID()) == this.m_record && ArraySize(this.m_seen) < 8 {
      ArrayPush(this.m_seen, weapon);
    };
  }

  public func Count() -> Int32 { return ArraySize(this.m_seen); }

  public func At(i: Int32) -> ref<WeaponObject> {
    if i >= 0 && i < ArraySize(this.m_seen) { return this.m_seen[i]; };
    return null;
  }
}

// Read-only diagnostics for the entity builder, before components initialize.
// Explicitly armed from CET; never changes the player's entity or inventory.
public class SSWeaponAssemblyProbe extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_lines: array<String>;

  public func Arm() -> Bool {
    this.Disarm();
    ArrayClear(this.m_lines);
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Extract", this, n"OnExtract")
      .AddTarget(EntityTarget.Type(n"WeaponObject"));
    return IsDefined(this.m_handler) && this.m_handler.IsRegistered();
  }

  public func Disarm() -> Void {
    if IsDefined(this.m_handler) {
      this.m_handler.Unregister();
      this.m_handler = null;
    };
  }

  private func Describe(label: String, components: array<ref<IComponent>>) -> Void {
    let line: String = label;
    let component: ref<IComponent>;
    for component in components {
      if IsDefined(component) && (component.IsA(n"entSkinnedMeshComponent") || component.IsA(n"entMeshComponent")) {
        line = line + " | " + NameToString(component.GetName());
        if StrLen(line) > 16000 { break; };
      };
    };
    ArrayPush(this.m_lines, line);
  }

  protected cb func OnExtract(evt: ref<EntityBuilderEvent>) -> Void {
    if ArraySize(this.m_lines) >= 48 { return; };
    let builder = evt.GetEntityBuilder();
    if !IsDefined(builder) { return; };
    ArrayPush(this.m_lines, "Record: " + TDBID.ToStringDEBUG(builder.GetRecordID()) + " | Appearance: " + NameToString(builder.GetAppearanceName()));
    let template = builder.GetTemplate();
    if IsDefined(template) {
      this.Describe("Template visual components", template.GetComponents());
    };
    if builder.HasAppearance() {
      let appearance = builder.GetAppearance();
      if IsDefined(appearance) {
        this.Describe("Appearance visual components", appearance.GetComponents());
      };
    };
    if builder.HasCustomAppearances() {
      let custom: ref<EntityBuilderAppearanceWrapper>;
      for custom in builder.GetCustomAppearances() {
        if ArraySize(this.m_lines) >= 48 { break; };
        if IsDefined(custom) {
          this.Describe("Custom appearance visual components", custom.GetComponents());
        };
      };
    };
  }

  public func Lines() -> array<String> { return this.m_lines; }
}


// Read-only lifecycle tracer: do not filter on item record, since it may be
// assigned only after the early callbacks. Correlate with a weak entity handle.
public class SSWeaponLifecycleProbe extends ScriptableService {
  private let m_handlers: array<ref<CallbackSystemHandler>>;
  private let m_entities: array<wref<WeaponObject>>;
  private let m_phases: array<CName>;
  private let m_records: array<TweakDBID>;
  private let m_counts: array<Int32>;

  private func Register(eventName: CName, callbackName: CName) -> Bool {
    let handler = GameInstance.GetCallbackSystem().RegisterCallback(eventName, this, callbackName);
    if !IsDefined(handler) || !handler.IsRegistered() { return false; };
    ArrayPush(this.m_handlers, handler);
    return true;
  }

  public func Arm() -> Bool {
    this.Disarm();
    ArrayClear(this.m_entities);
    ArrayClear(this.m_phases);
    ArrayClear(this.m_records);
    ArrayClear(this.m_counts);
    if !this.Register(n"Entity/Assemble", n"OnAssemble") ||
       !this.Register(n"Entity/Initialize", n"OnInitializeEntity") ||
       !this.Register(n"Entity/Attach", n"OnAttachEntity") ||
       !this.Register(n"Entity/AfterAttach", n"OnAfterAttachEntity") ||
       !this.Register(n"Entity/Reassemble", n"OnReassemble") {
      this.Disarm();
      return false;
    };
    return true;
  }

  public func Disarm() -> Void {
    let handler: ref<CallbackSystemHandler>;
    for handler in this.m_handlers {
      if IsDefined(handler) { handler.Unregister(); };
    };
    ArrayClear(this.m_handlers);
  }

  private func Capture(evt: ref<EntityLifecycleEvent>, phase: CName) -> Void {
    if ArraySize(this.m_phases) >= 64 { return; };
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) { return; };
    ArrayPush(this.m_entities, weapon);
    ArrayPush(this.m_phases, phase);
    ArrayPush(this.m_records, ItemID.GetTDBID(weapon.GetItemID()));
    ArrayPush(this.m_counts, ArraySize(weapon.GetComponents()));
  }

  protected cb func OnAssemble(evt: ref<EntityLifecycleEvent>) -> Void { this.Capture(evt, n"Assemble"); }
  protected cb func OnInitializeEntity(evt: ref<EntityLifecycleEvent>) -> Void { this.Capture(evt, n"Initialize"); }
  protected cb func OnAttachEntity(evt: ref<EntityLifecycleEvent>) -> Void { this.Capture(evt, n"Attach"); }
  protected cb func OnAfterAttachEntity(evt: ref<EntityLifecycleEvent>) -> Void { this.Capture(evt, n"AfterAttach"); }
  protected cb func OnReassemble(evt: ref<EntityLifecycleEvent>) -> Void { this.Capture(evt, n"Reassemble"); }

  public func Lines() -> array<String> {
    let result: array<String>;
    let i: Int32 = 0;
    while i < ArraySize(this.m_phases) {
      let line = NameToString(this.m_phases[i]) + " | record then: " + TDBID.ToStringDEBUG(this.m_records[i]) + " | components: " + IntToString(this.m_counts[i]);
      if IsDefined(this.m_entities[i]) {
        line = line + " | record now: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(this.m_entities[i].GetItemID()));
      };
      ArrayPush(result, line);
      i += 1;
    };
    return result;
  }
}


// Opt-in, one-shot geometry experiment. Only synthetic SCP preview records
// may receive the copied component. Never runs as part of normal transmog.
public class SSWeaponGeometryProbe extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_prototype: ref<entSkinnedMeshComponent>;
  private let m_target: TweakDBID;
  private let m_attempted: Bool;
  private let m_passes: Int32;
  private let m_lines: array<String>;
  private let m_entity: wref<WeaponObject>;

  public func Capture(source: ref<WeaponObject>, componentName: CName) -> Bool {
    this.Clear();
    if !IsDefined(source) || !source.IsAttached() { return false; };
    let component: ref<IComponent>;
    for component in source.GetComponents() {
      if IsDefined(component) && Equals(component.GetName(), componentName) {
        let mesh = component as entSkinnedMeshComponent;
        if IsDefined(mesh) {
          this.m_prototype = mesh.Clone() as entSkinnedMeshComponent;
          return IsDefined(this.m_prototype);
        };
      };
    };
    return false;
  }

  public func Arm(target: ItemID) -> Bool {
    this.Disarm();
    if !IsDefined(this.m_prototype) || !ItemID.IsValid(target) { return false; };
    this.m_target = ItemID.GetTDBID(target);
    // Restrict the experiment to specific synthetic default weapon previews.
    // Codeware copies components appended during Entity/Reassemble into the
    // pending component request; Entity/Attach did not retain our clone.
    if this.m_target != t"Items.SCP_Preset_Grad_Default__default" && this.m_target != t"Items.SCP_Preset_Liberty_Default__default" { return false; };
    this.m_attempted = false;
    this.m_passes = 0;
    ArrayClear(this.m_lines);
    this.m_entity = null;
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Reassemble", this, n"OnAttach")
      .AddTarget(EntityTarget.Type(n"WeaponObject"));
    return IsDefined(this.m_handler) && this.m_handler.IsRegistered();
  }

  protected cb func OnAttach(evt: ref<EntityLifecycleEvent>) -> Void {
    // Limit this explicitly armed experiment to one entity and eight passes.
    if this.m_passes >= 8 || !IsDefined(this.m_prototype) { return; };
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) || ItemID.GetTDBID(weapon.GetItemID()) != this.m_target { return; };
    if this.m_attempted {
      if !IsDefined(this.m_entity) || this.m_entity.GetEntityID() != weapon.GetEntityID() { return; };
    } else {
      this.m_attempted = true;
      this.m_entity = weapon;
    };
    this.m_passes += 1;
    let components = weapon.GetComponents();
    let line = "Pass " + IntToString(this.m_passes) + " | before: " + IntToString(ArraySize(components));
    let component: ref<IComponent>;
    for component in components {
      if IsDefined(component) && Equals(component.GetName(), this.m_prototype.GetName()) {
        ArrayPush(this.m_lines, line + " | clone already present");
        return;
      };
    };
    let mesh = this.m_prototype.Clone() as entSkinnedMeshComponent;
    if !IsDefined(mesh) {
      ArrayPush(this.m_lines, line + " | clone failed");
      return;
    };
    weapon.AddComponent(mesh);
    ArrayPush(this.m_lines, line + " | after: " + IntToString(ArraySize(weapon.GetComponents())) + " | " + NameToString(mesh.GetName()));
  }

  public func Lines() -> array<String> { return this.m_lines; }

  public func Attempted() -> Bool { return this.m_attempted; }
  public func Entity() -> ref<WeaponObject> { return this.m_entity; }

  public func Disarm() -> Void {
    if IsDefined(this.m_handler) {
      this.m_handler.Unregister();
      this.m_handler = null;
    };
  }

  public func Clear() -> Void {
    this.Disarm();
    this.m_prototype = null;
    this.m_entity = null;
    this.m_attempted = false;
    this.m_passes = 0;
    ArrayClear(this.m_lines);
  }
}


// Scoped read-only entity extraction tracer. Identify the desired custom
// appearance group by a caller-supplied component, not a weapon family.
public class SSWeaponExtractionIdentityProbe extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_marker: CName;
  private let m_roots: array<wref<Entity>>;
  private let m_lines: array<String>;
  private let m_ids: array<EntityID>;
  private let m_paths: array<Uint64>;
  private let m_detailMode: Int32;

  public func Arm(marker: CName) -> Bool {
    this.Disarm();
    this.m_detailMode = 0;
    ArrayClear(this.m_roots);
    ArrayClear(this.m_lines);
    ArrayClear(this.m_ids);
    ArrayClear(this.m_paths);
    if Equals(marker, n"") || Equals(marker, n"None") { return false; };
    this.m_marker = marker;
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Extract", this, n"OnExtract");
    return IsDefined(this.m_handler) && this.m_handler.IsRegistered();
  }

  // Opt-in detail stages. Inspect only inside the live native callback;
  // never retain appearance wrappers or expose them to CET.
  public func ArmDetails(marker: CName, includeResource: Bool) -> Bool {
    if !this.Arm(marker) { return false; };
    this.m_detailMode = 1;
    if includeResource { this.m_detailMode = 2; };
    return true;
  }

  public func Disarm() -> Void {
    if IsDefined(this.m_handler) {
      this.m_handler.Unregister();
      this.m_handler = null;
    };
  }

  private func Contains(components: array<ref<IComponent>>) -> Bool {
    let component: ref<IComponent>;
    for component in components {
      if IsDefined(component) && Equals(component.GetName(), this.m_marker) { return true; };
    };
    return false;
  }

  protected cb func OnExtract(evt: ref<EntityBuilderEvent>) -> Void {
    if ArraySize(this.m_lines) >= 16 { return; };
    let builder = evt.GetEntityBuilder();
    if !IsDefined(builder) || !builder.HasCustomAppearances() { return; };
    let groups = builder.GetCustomAppearances();
    let i: Int32 = 0;
    while i < ArraySize(groups) {
      if IsDefined(groups[i]) && this.Contains(groups[i].GetComponents()) {
        let root: ref<Entity>;
        if builder.HasEntity() {
          let template = builder.GetTemplate();
          if IsDefined(template) { root = template.GetEntity(); };
        };
        let weapon = root as WeaponObject;
        let line = "Type: " + NameToString(builder.GetEntityType()) + " | request record: " + TDBID.ToStringDEBUG(builder.GetRecordID()) +
          " | appearance: " + NameToString(builder.GetAppearanceName()) + " | custom group: " + IntToString(i) +
          "/" + IntToString(ArraySize(groups)) + " | group components: " + IntToString(ArraySize(groups[i].GetComponents()));
        if IsDefined(root) { line = line + " | root class: " + NameToString(root.GetClassName()); };
        if IsDefined(weapon) { line = line + " | item then: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(weapon.GetItemID())); };
        if this.m_detailMode >= 1 {
          let definition = groups[i].GetDefinition();
          if IsDefined(definition) {
            line = line + " | definition: " + NameToString(definition.name) + " | dependencies: " + IntToString(ArraySize(definition.resolvedDependencies));
          } else {
            line = line + " | definition: null";
          };
        };
        if this.m_detailMode >= 2 {
          let resource = groups[i].GetResource();
          if IsDefined(resource) {
            line = line + " | resource type: " + NameToString(resource.baseEntityType) + " / " + NameToString(resource.partType) +
              " | appearances: " + IntToString(ArraySize(resource.appearances));
            let appearance: ref<appearanceAppearanceDefinition>;
            for appearance in resource.appearances {
              if IsDefined(appearance) { line = line + " | " + NameToString(appearance.name); };
            };
          } else {
            line = line + " | resource: null";
          };
        };
        ArrayPush(this.m_lines, line);
        ArrayPush(this.m_roots, root);
        ArrayPush(this.m_ids, builder.GetEntityID());
        ArrayPush(this.m_paths, ResRef.GetHash(builder.GetTemplatePath()));
        if ArraySize(this.m_lines) >= 16 { return; };
      };
      i += 1;
    };
  }

  public func Count() -> Int32 { return ArraySize(this.m_lines); }

  public func LineAt(i: Int32) -> String {
    if i < 0 || i >= ArraySize(this.m_lines) { return ""; };
    let line = this.m_lines[i];
    let weapon = this.m_roots[i] as WeaponObject;
    if IsDefined(weapon) {
      line = line + " | item now: " + TDBID.ToStringDEBUG(ItemID.GetTDBID(weapon.GetItemID()));
    };
    return line;
  }

  public func BuilderIDAt(i: Int32) -> EntityID {
    if i >= 0 && i < ArraySize(this.m_ids) { return this.m_ids[i]; };
    let empty: EntityID;
    return empty;
  }

  public func TemplateHashAt(i: Int32) -> Uint64 {
    if i >= 0 && i < ArraySize(this.m_paths) { return this.m_paths[i]; };
    return 0u;
  }
}


// Experimental generic decal assembly bridge. Only an explicitly armed, exact
// inventory ItemID with the matching runtime preference can get extra clones.
// The source preview never survives in this service; clones are session only.
public class SSWeaponDecalAssembler extends ScriptableService {
  private let m_handler: ref<CallbackSystemHandler>;
  private let m_item: ItemID;
  private let m_variant: TweakDBID;
  private let m_templates: array<ref<entSkinnedMeshComponent>>;
  // Explicit, session-only proof of concept for the known Dex decal.
  // Never enabled by the normal runtime pipeline or written to a save.
  private let m_freshDex: Bool;
  private let m_freshAssignResource: Bool;
  private let m_freshClone: Bool;
  private let m_freshHash: Uint64;
  private let m_freshMask: Uint64;
  private let m_freshHasID: Bool;
  private let m_freshID: CRUID;
  private let m_freshMeshToken: ref<ResourceToken>;
  private let m_freshAppToken: ref<ResourceToken>;
  private let m_freshEarlyHandler: ref<CallbackSystemHandler>;
  private let m_freshEarlyAttachHandler: ref<CallbackSystemHandler>;
  private let m_freshEarlyTemplate: Uint64;
  private let m_freshEarlyAttempted: Bool;
  private let m_freshEarlyEntity: wref<WeaponObject>;
  private let m_freshExtractHandler: ref<CallbackSystemHandler>;
  private let m_freshExtractAttachHandler: ref<CallbackSystemHandler>;
  private let m_freshExtractAttempts: Int32;
  private let m_entity: wref<WeaponObject>;
  private let m_passes: Int32;
  private let m_trace: array<String>;
  private let m_traceItems: array<ItemID>;
  private let m_traceEntities: array<wref<WeaponObject>>;

  public func CapturePrototype(source: ref<WeaponObject>, componentName: CName) -> ref<entSkinnedMeshComponent> {
    if !IsDefined(source) || !source.IsAttached() { return null; };
    let component: ref<IComponent>;
    for component in source.GetComponents() {
      if IsDefined(component) && Equals(component.GetName(), componentName) {
        let mesh = component as entSkinnedMeshComponent;
        if IsDefined(mesh) { return mesh.Clone() as entSkinnedMeshComponent; };
      };
    };
    return null;
  }

  public func Arm(item: ItemID, variant: TweakDBID) -> Bool {
    this.Clear();
    ArrayClear(this.m_trace);
    ArrayClear(this.m_traceItems);
    ArrayClear(this.m_traceEntities);
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || !ItemID.IsValid(item) || !TDBID.IsValid(variant) || system.Variant(item) != variant {
      return false;
    };
    this.m_item = item;
    this.m_variant = variant;
    this.m_handler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Reassemble", this, n"OnReassemble")
      .AddTarget(EntityTarget.Type(n"WeaponObject"));
    return IsDefined(this.m_handler) && this.m_handler.IsRegistered();
  }

  public func AddPrototype(mesh: ref<entSkinnedMeshComponent>) -> Bool {
    if this.m_freshDex || !IsDefined(this.m_handler) || !IsDefined(mesh) || ArraySize(this.m_templates) >= 8 { return false; };
    let existing: ref<entSkinnedMeshComponent>;
    for existing in this.m_templates {
      if Equals(existing.GetName(), mesh.GetName()) { return false; };
    };
    ArrayPush(this.m_templates, mesh);
    return true;
  }

  public func ArmFreshDex(item: ItemID, variant: TweakDBID, resourceHash: Uint64, chunkMask: Uint64, assignResource: Bool, cloneFresh: Bool) -> Bool {
    if variant != t"Items.SCP_Preset_Liberty_Default__dex" || resourceHash == Cast<Uint64>(0u) { return false; };
    if !this.Arm(item, variant) { return false; };
    this.m_freshDex = true;
    this.m_freshAssignResource = assignResource;
    this.m_freshClone = cloneFresh;
    this.m_freshHash = resourceHash;
    this.m_freshMask = chunkMask;
    return true;
  }

  // Pass the real CRUID value obtained from a working component, not a Lua
  // number or Uint64 conversion. This remains an explicit session-only probe.
  public func SetFreshDexID(id: CRUID) -> Bool {
    if !this.m_freshDex || !this.IsArmed() { return false; };
    this.m_freshID = id;
    this.m_freshHasID = true;
    return true;
  }

  // Optional control: explicitly supply the loaded CMesh handle rather than
  // only the lazy mesh resource reference. Keep the token alive while armed.
  public func SetFreshDexMeshToken(token: ref<ResourceToken>) -> Bool {
    if !this.m_freshDex || !this.IsArmed() || !this.m_freshAssignResource || !IsDefined(token) || !token.IsLoaded() { return false; };
    if token.GetHash() != this.m_freshHash { return false; };
    let mesh = token.GetResource() as CMesh;
    if !IsDefined(mesh) { return false; };
    this.m_freshMeshToken = token;
    return true;
  }

  public func SetFreshDexAppearanceToken(token: ref<ResourceToken>) -> Bool {
    if !this.m_freshDex || !this.IsArmed() || !IsDefined(token) || !token.IsLoaded() { return false; };
    if token.GetHash() != 9110952330735885843ul { return false; };
    this.m_freshAppToken = token;
    return true;
  }

  // Experimental one-shot early registration. The item ID is not yet known
  // at Assemble, so scope to the explicitly supplied template and leave the
  // component disabled until AfterAttach confirms the exact selected item.
  public func SetFreshDexEarlyProbe(templateHash: Uint64) -> Bool {
    if !this.m_freshDex || !this.IsArmed() || !this.m_freshHasID || IsDefined(this.m_freshEarlyHandler) || IsDefined(this.m_freshExtractHandler) || templateHash == Cast<Uint64>(0u) { return false; };
    this.m_freshEarlyTemplate = templateHash;
    this.m_freshEarlyAttempted = false;
    this.m_freshEarlyHandler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Assemble", this, n"OnFreshEarlyAssemble").AddTarget(EntityTarget.Type(n"WeaponObject"));
    this.m_freshEarlyAttachHandler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/AfterAttach", this, n"OnFreshEarlyAttach").AddTarget(EntityTarget.Type(n"WeaponObject"));
    if IsDefined(this.m_freshEarlyHandler) && this.m_freshEarlyHandler.IsRegistered() && IsDefined(this.m_freshEarlyAttachHandler) && this.m_freshEarlyAttachHandler.IsRegistered() { return true; };
    this.Clear();
    return false;
  }

  protected cb func OnFreshEarlyAssemble(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) || this.m_freshEarlyAttempted { return; };
    if ResRef.GetHash(weapon.GetTemplatePath()) != this.m_freshEarlyTemplate {
      this.Trace(weapon, "early Assemble: template hash mismatch or not assigned");
      return;
    };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || system.Variant(this.m_item) != this.m_variant { return; };
    this.m_freshEarlyAttempted = true;
    this.m_freshEarlyEntity = weapon;
    let c: ref<IComponent>;
    for c in weapon.GetComponents() {
      if IsDefined(c) && Equals(c.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136") { this.Trace(weapon, "early Assemble: decal already present"); return; };
    };
    let fresh = this.BuildFreshDex();
    fresh.isEnabled = false;
    weapon.AddComponent(fresh);
    this.Trace(weapon, "early Assemble: added disabled fresh decal");
  }

  protected cb func OnFreshEarlyAttach(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) || !IsDefined(this.m_freshEarlyEntity) || weapon.GetEntityID() != this.m_freshEarlyEntity.GetEntityID() { return; };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || system.Variant(this.m_item) != this.m_variant || ItemID.GetTDBID(weapon.GetItemID()) != ItemID.GetTDBID(this.m_item) || ItemID.GetCombinedHash(weapon.GetItemID()) != ItemID.GetCombinedHash(this.m_item) {
      this.Trace(weapon, "early AfterAttach: item mismatch, leave disabled");
      return;
    };
    let c: ref<IComponent>;
    for c in weapon.GetComponents() {
      if IsDefined(c) && Equals(c.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136") {
        c.Toggle(true);
        this.Trace(weapon, "early AfterAttach: exact item, decal enabled");
        return;
      };
    };
    this.Trace(weapon, "early AfterAttach: exact item, component missing");
  }

  // The weapon root template is shared by other models. At Extract, the
  // per-request appearance wrapper exposes the actual model components.
  // Only a group containing the known source Liberty decal is eligible.
  public func SetFreshDexExtractProbe() -> Bool {
    if !this.m_freshDex || !this.IsArmed() || !this.m_freshHasID || IsDefined(this.m_freshEarlyHandler) || IsDefined(this.m_freshExtractHandler) { return false; };
    this.m_freshExtractAttempts = 0;
    this.m_freshExtractHandler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Extract", this, n"OnFreshExtract");
    this.m_freshExtractAttachHandler = GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/AfterAttach", this, n"OnFreshExtractAttach").AddTarget(EntityTarget.Type(n"WeaponObject"));
    if IsDefined(this.m_freshExtractHandler) && this.m_freshExtractHandler.IsRegistered() && IsDefined(this.m_freshExtractAttachHandler) && this.m_freshExtractAttachHandler.IsRegistered() { return true; };
    this.Clear();
    return false;
  }

  private func TryFreshExtractGroup(group: ref<EntityBuilderAppearanceWrapper>, weapon: ref<WeaponObject>) -> Bool {
    if !IsDefined(group) || this.m_freshExtractAttempts >= 6 { return false; };
    let sourceFound = false;
    let components = group.GetComponents();
    let c: ref<IComponent>;
    for c in components {
      if IsDefined(c) {
        if Equals(c.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136") { return false; };
        if Equals(c.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_n018507") { sourceFound = true; };
      };
    };
    if !sourceFound { return false; };
    this.m_freshExtractAttempts += 1;
    let fresh = this.BuildFreshDex();
    fresh.isEnabled = false;
    group.AddComponent(fresh);
    this.Trace(weapon, "Extract: Liberty group matched | before " + IntToString(ArraySize(components)) + " | after " + IntToString(ArraySize(group.GetComponents())));
    return true;
  }

  protected cb func OnFreshExtract(evt: ref<EntityBuilderEvent>) -> Void {
    if this.m_freshExtractAttempts >= 6 { return; };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || system.Variant(this.m_item) != this.m_variant { return; };
    let builder = evt.GetEntityBuilder();
    if !IsDefined(builder) { return; };
    let weapon: ref<WeaponObject>;
    if builder.HasEntity() {
      let template = builder.GetTemplate();
      if IsDefined(template) { weapon = template.GetEntity() as WeaponObject; };
    };
    if builder.HasCustomAppearances() {
      let group: ref<EntityBuilderAppearanceWrapper>;
      for group in builder.GetCustomAppearances() {
        if this.TryFreshExtractGroup(group, weapon) { return; };
      };
    };
    if builder.HasAppearance() { this.TryFreshExtractGroup(builder.GetAppearance(), weapon); };
  }

  protected cb func OnFreshExtractAttach(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) || ItemID.GetTDBID(weapon.GetItemID()) != ItemID.GetTDBID(this.m_item) || ItemID.GetCombinedHash(weapon.GetItemID()) != ItemID.GetCombinedHash(this.m_item) { return; };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || system.Variant(this.m_item) != this.m_variant { return; };
    let c: ref<IComponent>;
    for c in weapon.GetComponents() {
      if IsDefined(c) && Equals(c.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136") {
        c.Toggle(true);
        this.Trace(weapon, "Extract AfterAttach: exact item, decal enabled");
        return;
      };
    };
    this.Trace(weapon, "Extract AfterAttach: exact item, component missing");
  }

  // Keep the save-to-assembly handoff native. CET never needs to recreate
  // the CRUID from its 64-bit numerical representation.
  public func UseSavedFreshDexID() -> Bool {
    if !this.m_freshDex || !this.IsArmed() { return false; };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) { return false; };
    return system.ApplyDexProbeID(this.m_item, this);
  }

  // Build independent bindings for each component request; do not clone
  // an already assembled engine object or keep it alive across weapon draws.
  private func BuildFreshDex() -> ref<entSkinnedMeshComponent> {
    let mesh = new entSkinnedMeshComponent();
    let skinning = new entSkinningBinding();
    let parent = new entHardTransformBinding();
    mesh.name = n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136";
    if this.m_freshHasID { mesh.id = this.m_freshID; };
    if this.m_freshAssignResource {
      mesh.mesh *= ResRef.FromHash(this.m_freshHash);
    };
    if IsDefined(this.m_freshMeshToken) {
      mesh.meshResource = this.m_freshMeshToken.GetResource() as CMesh;
    };
    if IsDefined(this.m_freshAppToken) {
      mesh.appearancePath = this.m_freshAppToken.GetPath();
      mesh.appearanceName = n"dex";
    };
    mesh.meshAppearance = n"default";
    mesh.chunkMask = this.m_freshMask;
    mesh.LODMode = entMeshComponentLODMode.Appearance;
    mesh.isEnabled = true;
    skinning.bindName = n"Barrel";
    skinning.enabled = true;
    mesh.skinning = skinning;
    parent.bindName = n"Barrel";
    parent.enabled = true;
    mesh.parentTransform = parent;
    return mesh;
  }

  private func Trace(weapon: ref<WeaponObject>, line: String) -> Void {
    if ArraySize(this.m_trace) >= 96 { return; };
    ArrayPush(this.m_trace, line);
    let item: ItemID;
    if IsDefined(weapon) { item = weapon.GetItemID(); };
    ArrayPush(this.m_traceItems, item);
    ArrayPush(this.m_traceEntities, weapon);
  }

  protected cb func OnReassemble(evt: ref<EntityLifecycleEvent>) -> Void {
    let weapon = evt.GetEntity() as WeaponObject;
    if !IsDefined(weapon) { return; };
    if ItemID.GetTDBID(weapon.GetItemID()) != ItemID.GetTDBID(this.m_item) { return; };
    // The engine's transient assembly ItemID can fail direct equality even
    // when its inventory record and combined instance hash are identical.
    if ItemID.GetCombinedHash(weapon.GetItemID()) != ItemID.GetCombinedHash(this.m_item) {
      this.Trace(weapon, "matching record, different combined instance hash");
      return;
    };
    let system = SSRuntimeWeaponSystem.Get();
    if !IsDefined(system) || system.Variant(this.m_item) != this.m_variant {
      this.Trace(weapon, "matching ItemID, preference unavailable or different");
      return;
    };
    if this.m_freshDex && (IsDefined(this.m_freshEarlyHandler) || IsDefined(this.m_freshExtractHandler)) {
      this.Trace(weapon, "Reassemble skipped: early control active");
      return;
    };
    if !IsDefined(this.m_entity) || this.m_entity.GetEntityID() != weapon.GetEntityID() {
      this.m_entity = weapon;
      this.m_passes = 0;
    };
    if this.m_passes >= 8 { this.Trace(weapon, "pass limit"); return; };
    this.m_passes += 1;
    let components = weapon.GetComponents();
    let line = "pass " + IntToString(this.m_passes) + " | before " + IntToString(ArraySize(components)) + " | prototypes " + IntToString(ArraySize(this.m_templates));
    let prototype: ref<entSkinnedMeshComponent>;
    let component: ref<IComponent>;
    if this.m_freshDex {
      for component in components {
        if IsDefined(component) && Equals(component.GetName(), n"w_handgun__constitutional_liberty__base1_01_decal_d01_dex5136") {
          this.Trace(weapon, line + " | fresh Dex already present");
          return;
        };
      };
      let fresh = this.BuildFreshDex();
      if this.m_freshHasID { line += " | typed CRUID copied"; };
      if IsDefined(this.m_freshMeshToken) { line += " | loaded mesh handle assigned"; };
      if IsDefined(this.m_freshAppToken) { line += " | source appearance assigned"; };
      if this.m_freshClone {
        fresh = fresh.Clone() as entSkinnedMeshComponent;
        if !IsDefined(fresh) {
          this.Trace(weapon, line + " | fresh Dex control clone failed");
          return;
        };
        line += " | cloned fresh component";
      };
      weapon.AddComponent(fresh);
      this.Trace(weapon, line + " | fresh Dex constructed | after AddComponent: " + IntToString(ArraySize(weapon.GetComponents())) + (this.m_freshAssignResource ? " | resource assigned" : " | empty resource"));
      return;
    };
    for prototype in this.m_templates {
      let present = false;
      for component in components {
        if IsDefined(component) && Equals(component.GetName(), prototype.GetName()) {
          present = true;
          break;
        };
      };
      if !present {
        let mesh = prototype.Clone() as entSkinnedMeshComponent;
        if IsDefined(mesh) {
          weapon.AddComponent(mesh);
          line += " | added " + NameToString(mesh.GetName());
        } else {
          line += " | clone failed";
        };
      } else {
        line += " | already present " + NameToString(prototype.GetName());
      };
    };
    this.Trace(weapon, line + " | after " + IntToString(ArraySize(weapon.GetComponents())));
  }

  public func Lines() -> array<String> { return this.m_trace; }
  public func ItemAt(i: Int32) -> ItemID { return this.m_traceItems[i]; }
  public func EntityAt(i: Int32) -> ref<WeaponObject> { return this.m_traceEntities[i]; }
  public func IsArmed() -> Bool { return IsDefined(this.m_handler) && this.m_handler.IsRegistered(); }
  public func TemplateCount() -> Int32 { return ArraySize(this.m_templates); }

  public func Clear() -> Void {
    if IsDefined(this.m_freshExtractHandler) { this.m_freshExtractHandler.Unregister(); };
    if IsDefined(this.m_freshExtractAttachHandler) { this.m_freshExtractAttachHandler.Unregister(); };
    this.m_freshExtractHandler = null;
    this.m_freshExtractAttachHandler = null;
    this.m_freshExtractAttempts = 0;
    if IsDefined(this.m_freshEarlyHandler) { this.m_freshEarlyHandler.Unregister(); };
    if IsDefined(this.m_freshEarlyAttachHandler) { this.m_freshEarlyAttachHandler.Unregister(); };
    this.m_freshEarlyHandler = null;
    this.m_freshEarlyAttachHandler = null;
    this.m_freshEarlyAttempted = false;
    this.m_freshEarlyEntity = null;
    if IsDefined(this.m_handler) { this.m_handler.Unregister(); };
    this.m_handler = null;
    this.m_entity = null;
    this.m_passes = 0;
    this.m_freshDex = false;
    this.m_freshAssignResource = false;
    this.m_freshClone = false;
    this.m_freshHasID = false;
    this.m_freshMeshToken = null;
    this.m_freshAppToken = null;
    this.m_freshHash = 0u;
    this.m_freshMask = 0u;
    ArrayClear(this.m_templates);
  }
}

