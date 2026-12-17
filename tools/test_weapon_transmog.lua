-- Run from repository root: lua tools/test_weapon_transmog.lua
local path = os.getenv("SCP_WEAPON_RUNTIME_MODULE")
  or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_transmog.lua"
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
SCPInventoryVariants = {
  GetVariants = function(id) return catalogue[id] or {} end,
  GetIconicVariants = function() return {} end,
}
local memory, loaded, loads, iconHook = {}, false, 0, nil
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
TweakDB = { GetRecord = function() return {} end, GetFlat = function(_, path)
  if path == shigureDefault .. ".iconPath" then return "shigure_clean_icon" end
  if path == shigure2077 .. ".iconPath" then return "shigure_worn_icon" end
  return "gold_icon"
end }
ObserveBefore = function(_, _, cb) iconHook = cb end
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
local resolverModule = dofile(os.getenv("SCP_WEAPON_RESOLVER_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_appearance_resolver.lua")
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
local runtime = dofile(path)(utils, weaponData, resolver)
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
-- Accept an existing legacy look as the source, preserving the original ID.
assert(runtime.select(legacy, neon).ok)
assert(memory.gun.variant == neon)
assert(not runtime.select(legacy, "Items.SCP_Preset_Omaha_Pimp__pimp1").ok)
runtime.install_icon_hook()
local tile = { itemData = { ID = "gun", IconPath = "vanilla" } }
iconHook(tile)
assert(tile.itemData.IconPath == "gold_icon")
local otherTile = { itemData = { ID = "other", IconPath = "vanilla" } }
iconHook(otherTile)
assert(otherTile.itemData.IconPath == "vanilla")
assert(runtime.select(legacy, gold).ok and not state:HasPreferences())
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
-- The selection is persistent and the icon can be drawn before the model.
local shigureEntity = weapon
weapon = nil
assert(runtime.select(shigureChoice, shigure2077).ok)
assert(memory.gun.look == "shigure_2077")
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "default")
local shigureTile = { itemData = { ID = "gun", IconPath = "vanilla" } }
iconHook(shigureTile)
assert(shigureTile.itemData.IconPath == "shigure_worn_icon")
assert(runtime.select(shigureChoice, shigureDefault).ok)
iconHook(shigureTile)
assert(shigureTile.itemData.IconPath == "shigure_clean_icon")
assert(runtime.select(shigureChoice, shigure2077).ok)
weapon = shigureEntity
runtime.tick(0.25)
assert(shigureBody.meshAppearance.value == "old" and shigureDecal.calls == 0)

assert(runtime.forget("gun"))
data.internalParts, weapon, preview = originalParts, originalWeapon, originalPreview

-- Exercise the picker entry and runtime undo/redo. A legacy replacement call
-- is a test failure, including when a look is unsupported or the key is stale.
local uiPath = os.getenv("SCP_INVENTORY_MODULE")
  or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/inventory_ui.lua"
utils.is_valid_item_id = function() return true end
utils.has_tag = function() return true end
utils.get_display_name = function() return "Nue" end
utils.push = table.insert
weaponData.variants = { models = { nue = { label = "Nue" } } }
weaponData.classify_weapon = function() return true end
weaponData.is_crafted_weapon = function() return false end
weaponData.get_current_variant_id = function() return nil end
weaponData.pick_default_variant_id = function() return nil end
Game.GetScriptableServiceContainer = function() return { GetService = function()
  return { SetSkinHistory = function() end, NotifySwapFinished = function() end,
    SkinStepFailed = function() end }
end } end
local swapEngine = {
  get_context = function() return { ts = ts, player = player } end,
  get_equipped_weapon_slots = function() return {} end,
  get_inventory_items = function() return { { GetID = function() return "gun" end } } end,
  perform_swap = function() error("legacy weapon swap called") end,
}
local ui = dofile(uiPath)(utils, weaponData, swapEngine)
ui.weaponTransmog = runtime
ui.swap_native("gun", default, gold)
assert(memory.gun.look == "pimp1")
ui.swap_native("wrong-key", default, neon)
assert(memory.gun.look == "pimp1")
ui.swap_native("gun", default, neon)
assert(memory.gun.look == "neon2")
ui.step_skin("undo", "gun", default)
assert(memory.gun.look == "pimp1")
ui.step_skin("undo", "gun", default)
assert(not state:HasPreferences())
ui.step_skin("redo", "gun", default)
assert(memory.gun.look == "pimp1")
ui.swap_native("gun", default, "Items.SCP_Preset_Nue_Default__jackie")
assert(memory.gun.look == "pimp1")
print("Runtime weapon transmog tests passed")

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
local cold=dofile(path)(utils,weaponData,resolver)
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
cold.decals={deferPreview=function(id,variant)assert(id=="gun" and variant==gold);return true end}
previewBody.meshAppearance=CName.new("default")
cold.tick(.25)
assert(previewBody.meshAppearance.value=="default")
cold.decals.deferPreview=function()return false end
cold.tick(.25)
assert(previewBody.meshAppearance.value=="pimp1")
print("Holstered preview copy identity, ambiguous rejection and deferred material change passed")

-- Old record conversion carries the exact selected finish onto the new ID.
local old = "Items.SCP_Preset_Nue_Pimp__pimp1"
local bonus = "Items.SCPB2_Preset_Nue_Pimp__pimp1"
local fallback = "Items.Preset_Nue_Pimp"
local plan = assert(runtime.planLegacy("legacy", old, default, fallback))
assert(plan.original == default and plan.variant == gold and plan.look == "pimp1")
assert(runtime.stageLegacy("replacement", plan))
assert(memory.replacement.variant == gold)
runtime.forget("replacement")
assert(not memory.replacement)
assert(runtime.planLegacy("legacy", bonus, default, fallback).variant == gold)
assert(not runtime.planLegacy("legacy", "Items.SCP_Preset_Nue_Default__missing", default, fallback))
assert(not runtime.planLegacy("legacy", old, grad, grad))
state:Remember("legacy", CName.new("neon2"), TweakDBID.new(neon))
assert(runtime.planLegacy("legacy", old, default, fallback).variant == neon)
state:Forget("legacy")
local original = assert(runtime.planLegacy("legacy", "Items.SCPB_Preset_Nue_Default__original", default, default))
assert(original.variant == "" and runtime.stageLegacy("replacement", original))
assert(not memory.replacement)
print("Legacy migration maps original, bonus and runtime-preferred finishes; unsupported records fail closed")
