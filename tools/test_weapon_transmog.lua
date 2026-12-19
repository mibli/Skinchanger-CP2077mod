-- Run from repository root: lua tools/test_weapon_transmog.lua
local basePath = "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/"
local path = os.getenv("SCP_WEAPON_RUNTIME_MODULE") or basePath .. "shaker/weapon_transmog.lua"
local iron = dofile(basePath .. "lib/ironfixer.lua")
local function newRuntime(utils, weaponData, resolver)
  return dofile(path)(utils, weaponData, resolver, nil, iron)
end
local default = "Items.Preset_Nue_Default"
local gold = "Items.SCP_Preset_Nue_Pimp__pimp1"
local neon = "Items.SCP_Preset_Nue_Neon__neon2"
local grad = "Items.Preset_Grad_Military"
local gradNeon = "Items.SCP_Preset_Grad_Neon__neon2"
local gradSoviet = "Items.SCP_Preset_Grad_Default__soviet"
local shigure = "Items.Preset_Saratoga_Arasaka_2077_Unbreakable"
local shigureDefault = "Items.SCP_Preset_Saratoga_Arasaka_2077__shigure_default"
local shigure2077 = "Items.SCP_Preset_Saratoga_Arasaka_2077__shigure_2077"
local catalogue = {
  [default] = { { id = gold }, { id = neon }, { id = "Items.SCP_Preset_Nue_Default__jackie" } },
  [grad] = { { id = gradNeon }, { id = gradSoviet } },
  [shigure] = { { id = shigureDefault }, { id = shigure2077 } },
}
catalogue["Items.Preset_Nue_Pimp"] = catalogue[default]
SSInventoryVariants = {
  GetVariants = function(id) return catalogue[id] or {} end,
  GetIconicVariants = function() return {} end,
}
local memory, loaded, loads = {}, false, 0
local state = {}
function state:HasPreferences() return next(memory) ~= nil end
function state:LookName(id) return memory[id] and memory[id].look or "" end
local debugUnknown=false
function state:VariantName(id) return memory[id] and (debugUnknown and "<TDBID:56B2B254:2A>" or memory[id].variant) or "" end
function state:Variant(id) return memory[id] and TweakDBID.new(memory[id].variant) end
function state:Remember(id, look, variant) memory[id] = { look = look.value, variant = variant.name }; return true end
function state:Forget(id) memory[id] = nil end
CName = { new = function(value) return { value = value } end }
local hashes, hashCount = {}, 0
TweakDBID = { new = function(value)
  if not hashes[value] then hashCount=hashCount+1;hashes[value]=hashCount end
  return {name=value,hash=hashes[value],length=#value}
end }
TweakDB = { GetRecord = function() return {} end }
local function component(name, hash)
  return {
    mesh = { hash = hash }, meshAppearance = CName.new("default"), calls = 0,
    GetName = function() return CName.new(name) end,
    ChangeAppearance = function(self, look) self.calls = self.calls + 1; self.meshAppearance = look; return true end,
  }
end
local body = component("w_handgun__tsunami_nue__base1_018463", "11ULL")
local mag = component("w_handgun__tsunami_nue__mag_std_01", "12ULL")
local diode = component("w_handgun__tsunami_nue__base1_01_diode_back", "13ULL")
local scope = component("w_att__scope_short_01_015017", "14ULL")
local silencer = component("w_att__power_01_018467", "15ULL")
local duplicate = component("w_handgun__tsunami_nue__base1_123", "11ULL")
local data = { internalParts = {
  { baseId = "Items.w_handgun__tsunami_nue__rcv1" },
  { baseId = "Items.w_handgun__tsunami_nue__mag_std" },
} }
local function entity(id, components)
  return { GetItemID = function() return id end, IsAttached = function() return true end,
    GetComponents = function() return components end, GetItemData = function() return data end }
end
local originalWeapon = entity("gun", { body, duplicate, mag, diode, scope, silencer })
local weapon = originalWeapon
local previewBody = component("w_handgun__tsunami_nue__base1_018463", "11ULL")
local preview = entity("preview-gun", { previewBody })
local player = { GetWeaponRight = function() return weapon end }
local puppet = { IsAttached = function() return true end }
local ts = {
  GetItemData = function() return data end,
  GetItemInSlot = function() return preview end,
  CreatePreviewItemID = function(_, id) return "preview-" .. id end,
}
local function app(name) return { name = CName.new(name) } end
local meshLooks = {
  ["14768798123914893417ULL"] = { app("default"), app("panam"), app("buck"), app("military1"), app("military2"), app("neon1"), app("neon2"), app("pimp1"), app("pimp2"), app("scav"), app("soviet") },
  ["4108776956731999944ULL"] = { app("default"), app("old") },
}
Game = {
  GetPlayer = function() return player end,
  GetTransactionSystem = function() return ts end,
  GetScriptableSystemsContainer = function() return { Get = function() return state end } end,
  GetAllBlackboardDefs = function() return { UI_System = { IsInMenu = 1 } } end,
  GetBlackboardSystem = function() return { Get = function() return { GetBool = function() return true end } end } end,
  GetPlayerSystem = function() return { GetInventoryPuppet = function() return puppet end } end,
  GetResourceDepot = function() return { LoadResource = function(_, hash)
    loads = loads + 1
    assert(hash ~= "14ULL" and hash ~= "15ULL", "attachment must not be loaded")
    return { IsLoaded = function() return loaded end, IsFailed = function() return false end,
      GetResource = function() return { appearances = meshLooks[hash] or (hash == "13ULL" and { app("default") }
        or { app("default"), app("pimp1"), app("neon2") }) } end }
  end } end,
}
local utils = { item_instance_key = function(id) return id or "" end, base_id_from_item_id = function() return default end }
local weaponData = {
  inspect_weapon_parts = function(d) return d end,
  get_model_for_base_id = function(id) return id:find("Nue", 1, true) and "nue" or "other" end,
}
local resolverModule = dofile(os.getenv("SCP_WEAPON_RESOLVER_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_appearance_resolver.lua")
local function map_for(look, components)
  local map = {}
  for _, c in ipairs(components) do map[resolverModule.mesh_key(c)] = look end
  map[resolverModule.mesh_key(diode)] = "default"
  return map
end
local maps = {
  [gold] = map_for("pimp1", { body, mag, duplicate }),
  [neon] = map_for("neon2", { body, mag, duplicate }),
  ["Items.SCP_Preset_Nue_Default__jackie"] = {},
  [gradNeon] = { ["w_rifle_sniper__techtronika_grad__base1_015286\t14768798123914893417"] = "neon2" },
  [gradSoviet] = { ["w_rifle_sniper__techtronika_grad__base1_015286\t14768798123914893417"] = "soviet" },
  [shigureDefault] = { ["w_smg__militech_saratoga__base1_012530\t4108776956731999944"] = "default" },
  [shigure2077] = { ["w_smg__militech_saratoga__base1_012530\t4108776956731999944"] = "old" },
}
local resolver = {
  get = function(id) return maps[id] end,
  mesh_key = resolverModule.mesh_key,
  request = function() end,
  bind_id = function(key,id) assert(id and id.hash) end,
  tick = function() end,
  shutdown = function() end,
}
local runtime = newRuntime(utils, weaponData, resolver)
local selected = { baseId = default, itemID = "gun" }
assert(runtime.select(selected, gold).ok)
assert(memory.gun.look == "pimp1")
runtime.tick(0.25)
assert(body.calls == 0 and loads == 3)
loaded = true
runtime.tick(0.25)
assert(body.meshAppearance.value == "pimp1" and duplicate.meshAppearance.value == "pimp1")
assert(mag.meshAppearance.value == "pimp1" and previewBody.meshAppearance.value == "pimp1")
assert(diode.calls == 0 and scope.calls == 0 and silencer.calls == 0)
runtime.tick(0.25)
assert(body.calls == 1 and loads == 3)
assert(runtime.select(selected, neon).ok)
runtime.tick(0.25)
assert(body.meshAppearance.value == "neon2" and loads == 3)
assert(not runtime.select(selected, "Items.SCP_Preset_Nue_Default__jackie").ok)
assert(not runtime.select(selected, "Items.SCP_Preset_Omaha_Pimp__pimp1").ok)
local legacy = { baseId = gold, itemID = "gun" }
-- Standalone runtime must never act on an old mod record.
assert(not runtime.select(legacy, neon).ok)
assert(memory.gun.variant == neon)
assert(not runtime.select(legacy, "Items.SCP_Preset_Omaha_Pimp__pimp1").ok)
assert(not runtime.select(legacy, gold).ok and state:HasPreferences())
assert(runtime.select(selected, default).ok and not state:HasPreferences())
-- Grad's compound weapon class and Shigure's different item/render class
-- come directly from the in-game dumps. Match the shared family, not class.
local originalParts, originalPreview = data.internalParts, preview
preview = nil
local function test_family(base, partName, componentName, hash, target, expected, initial, extra)
  data.internalParts = { { baseId = partName } }
  local body = component(componentName, hash)
  if initial then body.meshAppearance = CName.new(initial) end
  weapon = entity("gun", { body, scope, silencer, extra })
  local choice = { baseId = base, itemID = "gun" }
  assert(runtime.select(choice, target).ok)
  runtime.tick(0.25)
  assert(body.meshAppearance.value == expected)
  assert(scope.calls == 0 and silencer.calls == 0)
  return choice, body
end
local gradChoice, gradBody = test_family(grad, "Items.w_rifle_sniper__techtronika_grad__rcv1",
  "w_rifle_sniper__techtronika_grad__base1_015286", "14768798123914893417ULL", gradNeon, "neon2")
assert(runtime.select(gradChoice, gradSoviet).ok)
runtime.tick(0.25)
assert(gradBody.meshAppearance.value == "soviet")
assert(runtime.forget("gun"))
local shigureDecal = component("w_smg__militech_saratoga__base1_01_decal_n01_default5021", "13ULL")
local shigureChoice, shigureBody = test_family(shigure, "Items.w_submachinegun__militech_saratoga__rcv1",
  "w_smg__militech_saratoga__base1_012530", "4108776956731999944ULL", shigureDefault, "default", "old", shigureDecal)
assert(shigureBody.calls == 1 and shigureDecal.calls == 0)
assert(memory.gun.look == "shigure_default")
assert(runtime.select(shigureChoice, shigure2077).ok)
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "old" and shigureBody.calls == 2)
assert(shigureDecal.calls == 0 and memory.gun.look == "shigure_2077")
assert(runtime.current("gun") == shigure2077)
assert(runtime.select(shigureChoice, shigureDefault).ok)
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "default" and shigureBody.calls == 3)
assert(shigureDecal.calls == 0 and scope.calls == 0 and silencer.calls == 0)
-- A finish can be selected on an undrawn gun with no inventory puppet.
-- The selection is persistent before the model is drawn.
local shigureEntity = weapon
weapon = nil
assert(runtime.select(shigureChoice, shigure2077).ok)
assert(memory.gun.look == "shigure_2077")
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "default")
assert(runtime.current("gun") == shigure2077)
assert(runtime.select(shigureChoice, shigureDefault).ok)
assert(runtime.current("gun") == shigureDefault)
assert(runtime.select(shigureChoice, shigure2077).ok)
weapon = shigureEntity
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "old" and shigureDecal.calls == 0)

assert(runtime.forget("gun"))
data.internalParts, weapon, preview = originalParts, originalWeapon, originalPreview

-- Exercise standalone selection without UI or any legacy fallback.
assert(runtime.select(selected,gold).ok)
assert(memory.gun.look=="pimp1")
assert(not runtime.select(legacy,neon).ok)
assert(memory.gun.look=="pimp1")
print("Standalone runtime weapon transmog passed")

-- During a save reload, the UI blackboard can be absent while the player exists.
local oldBB,oldPlayer,oldContainer,oldPS=Game.GetBlackboardSystem,Game.GetPlayer,Game.GetScriptableSystemsContainer,Game.GetPlayerSystem
Game.GetBlackboardSystem=function() return {Get=function() return nil end} end
assert(runtime.preview()==nil and not runtime.ready())
runtime.tick(.25)
Game.GetBlackboardSystem=oldBB
Game.GetPlayerSystem=function() return nil end
assert(runtime.preview()==nil)
Game.GetPlayerSystem=oldPS
Game.GetPlayer=function() return nil end
assert(not runtime.ready())
Game.GetPlayer=oldPlayer
Game.GetScriptableSystemsContainer=function() return nil end
assert(not runtime.ready())
Game.GetScriptableSystemsContainer=oldContainer
assert(runtime.ready())
print("Transient world and preview availability tests passed")

-- A fresh Lua session cannot depend on the debug name being registered.
debugUnknown=true
local cold=newRuntime(utils,weaponData,resolver)
assert(cold.current("gun")==gold, "recover exact name from catalogue using native ID")
-- Even if a modded catalogue entry is unavailable, the raw native ID is bound.
local bound
resolver.bind_id=function(key,id) bound={key=key,id=id} end
memory.gun={look="unknown",variant="Items.SCP_Preset_Unknown__custom"}
local unknown=cold.current("gun")
assert(unknown=="<TDBID:56B2B254:2A>" and bound.id.name==memory.gun.variant)
debugUnknown=false
assert(cold.current("gun")==unknown, "do not change a pending job's key on name registration")
print("Cold-start native ID recovery passed")
-- Equipped slot enumeration must not need a drawn weapon or UI blackboard.
local originalContainer, originalWeapon = Game.GetScriptableSystemsContainer, weapon
weapon=nil
memory.gun={look="pimp1",variant=gold}
ItemID={IsValid=function(id)return id=="gun" or id=="other" end}
gamedataEquipmentArea={Weapon="Weapon"}
ts.HasItem=function(_,p,id) return p==player and id=="gun" end
local equipment={GetItemInEquipSlot=function(_,area,slot) assert(area=="Weapon");return slot==0 and "gun" or slot==1 and "other" or nil end}
Game.GetScriptableSystemsContainer=function()return {Get=function(_,name)
  if name=="EquipmentSystem" then return {GetPlayerData=function(_,p) assert(p==player);return equipment end} end
  return state
end}end
local variants,attached=cold.equippedFinishes()
assert(#variants==1 and variants[1]==gold and not attached)
Game.GetScriptableSystemsContainer=originalContainer;weapon=originalWeapon
print("Equipped finish discovery before drawing passed")

-- A displayed preview copy can be mapped to an original equipped gun even
-- while holstered. Ambiguous preview IDs and unrelated entities fail closed.
weapon=nil
preview=entity("preview-gun",{previewBody})
preview.GetEntityID=function()return {hash=123}end
ts.HasItem=function(_,p,id)return p==player and (id=="gun" or id=="other")end
Game.GetScriptableSystemsContainer=function()return {Get=function(_,name)
  if name=="EquipmentSystem" then return {GetPlayerData=function()return equipment end} end
  return state
end}end
assert(cold.previewOriginalID(preview)=="gun")
local unrelated=entity("preview-gun",{})
unrelated.GetEntityID=function()return {hash=124}end
assert(cold.previewOriginalID(unrelated)==nil)
local oldPreviewID=ts.CreatePreviewItemID
ts.CreatePreviewItemID=function()return "preview-gun"end
assert(cold.previewOriginalID(preview)==nil)
ts.CreatePreviewItemID=oldPreviewID
-- Native bridge permits only the explicitly normalized identity. The mock
-- models that result; engine semantics are covered by in-game validation.
preview.GetItemID=function() return "preview-gun-copy" end
IronFixerPreviewIdentity={Matches=function(expected,actual)
  return expected=="preview-gun" and actual=="preview-gun-copy"
end}
assert(cold.previewOriginalID(preview)=="gun")
IronFixerPreviewIdentity=nil
preview.GetItemID=function() return "preview-gun" end
cold.decals={deferPreview=function(id,variant)assert(id=="gun" and variant==gold);return true end}
previewBody.meshAppearance=CName.new("default")
cold.tick(.25)
assert(previewBody.meshAppearance.value=="default")
cold.decals.deferPreview=function()return false end
cold.tick(.25)
assert(previewBody.meshAppearance.value=="pimp1")
print("Holstered preview copy identity, ambiguous rejection and deferred material change passed")


-- Native donor with an empty appearanceName and unavailable recovered
-- names must select, persist, rebind, and restore purely by typed ID.
local base = TweakDBID.new("Items.Preset_Yukimura_Default")
local donor = TweakDBID.new("Items.Preset_Yukimura_Trauma")
local token = "native:" .. string.format("%.0f", donor.hash + donor.length * 4294967296)
local original = { id=base }
local selectedNative = {baseId="<unresolved>", itemID=original}
SSNativeWeapons = {IsKnown=function(id) return id.hash == base.hash or id.hash == donor.hash end}
SSInventoryVariants.Appearance = function() error("Native selection must not read appearanceName") end
SSInventoryVariants.GetVariantsById = function(id)
  assert(id.hash == base.hash)
  return {{id=token, record=donor, label="Trauma"}}
end
SSInventoryVariants.GetIconicVariantsById = function() return {} end
SSInventoryVariants.GetVariants = function() error("Native selection must not resolve base name") end
local nameReads = 0
state.VariantName = function() nameReads=nameReads+1; error("Native restore must not resolve name") end
ts.GetItemInSlot = function() return nil end
local nativeRuntime = newRuntime(utils,weaponData,resolver)
weapon = nil
assert(nativeRuntime.select(selectedNative,token).ok)
assert(memory[original].variant == donor.name and memory[original].look == "native")
assert(bound.key == token and bound.id.name == donor.name)
assert(not nativeRuntime.select(selectedNative,"native:999").ok)
assert(memory[original].variant == donor.name)
local reopened=newRuntime(utils,weaponData,resolver)
assert(reopened.current(original)==token and bound.id.name==donor.name)
assert(nameReads==0)
local resetQueued=false
reopened.refreshBridge={queue=function(id,variant,expected,origin)
  assert(id==original and variant=="" and next(expected)==nil and origin=="reset")
  assert(memory[original]==nil,"clear preference before scheduling original rebuild")
  resetQueued=true;return true
end}
assert(reopened.select(selectedNative,"original").ok and memory[original]==nil and resetQueued)
print("Native visual donor selection, exact-ID recovery and original restoration passed")
