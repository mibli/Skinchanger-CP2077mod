-- Run from repository root: lua tools/test_scope_transmog.lua
local modulePath = os.getenv("SCP_RUNTIME_MODULE")
  or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/scope_transmog.lua"
local target = "Items.SCP_w_att_scope_short_01__scp_custom_graphite"
local military = "Items.SCP_w_att_scope_short_01__military1"
local neon = "Items.SCP_w_att_scope_short_01__neon1"
local default = "Items.SCP_w_att_scope_short_01__default"
local original = "Items.w_att_scope_short_01_Generated"
local pack, recordExists, inMenu, iconExists = true, true, true, true
local preferences, iconHook = {}, nil
local state = {}
function state:HasPreferences() return next(preferences) ~= nil end
function state:Remember(id, look, variant)
  preferences[id] = { look = look.value, variant = variant }
  return true
end
function state:LookName(id)
  return recordExists and preferences[id] and preferences[id].look or ""
end
function state:VariantName(id) return preferences[id] and preferences[id].variant or "" end
function state:Forget(id) preferences[id] = nil end

CName = { new = function(value) return { value = value } end }
TweakDBID = { new = function(value) return value end }
TweakDB = {
  GetRecord = function() return recordExists and {} or nil end,
  GetFlat = function() return iconExists and "scope_icon" or nil end,
}
ModArchiveExists = function() return pack end
ObserveBefore = function(class, method, callback)
  assert(class == "InventoryItemDisplayController" and method == "UpdateIcon")
  iconHook = callback
end

local function component(name, hash)
  return {
    mesh = hash and { hash = hash } or nil,
    meshAppearance = CName.new("default"), calls = 0,
    GetName = function() return CName.new(name) end,
    ChangeAppearance = function(self, look)
      self.meshAppearance = look
      self.calls = self.calls + 1
      return true
    end,
  }
end

local housing = component("w_att__scope_short_01_015017", "15486276965052571319ULL")
local decal = component("w_att__scope_short_01_01_decals_d7337", "123ULL")
local misleading = component("w_att__scope_short_01_7410", "999ULL")
local nonMesh = component("Scope")
local previewHousing = component("w_att__scope_short_01_015017", "15486276965052571319ULL")
local scope = { itemID = "scope-1", baseId = original }
local previewScope = { itemID = "copy-scope-1", baseId = original }
local function entity(id, attachment, components)
  return {
    GetItemID = function() return id end,
    GetItemData = function() return attachment end,
    GetComponents = function() return components end,
    IsAttached = function() return true end,
  }
end
local components = { housing, decal, misleading, nonMesh }
local weapon = entity("gun-1", scope, components)
local previewWeapon = entity("preview-gun-1", previewScope, { previewHousing })
local player, puppet = {}, { IsAttached = function() return true end }
local ts = {
  GetItemData = function(_, _, id)
    if id == "gun-1" then return scope end
    if id == "preview-gun-1" then return previewScope end
  end,
  GetItemInSlot = function(_, owner) return owner == player and weapon or previewWeapon end,
  CreatePreviewItemID = function(_, id) return "preview-" .. id end,
}
Game = {
  GetPlayer = function() return player end,
  GetTransactionSystem = function() return ts end,
  GetScriptableSystemsContainer = function() return { Get = function() return state end } end,
  GetPlayerSystem = function() return { GetInventoryPuppet = function() return puppet end } end,
  GetAllBlackboardDefs = function() return { UI_System = { IsInMenu = 1 } } end,
  GetBlackboardSystem = function()
    return { Get = function() return { GetBool = function() return inMenu end } end }
  end,
}
local utils = { item_instance_key = function(id) return id or "" end }
local weaponData = { inspect_weapon_parts = function(data) return data end }
local swapEngine = { find_scope_part = function(data) return data end }
local runtime = dofile(modulePath)(utils, weaponData, swapEngine)
local selected = { itemID = "gun-1" }

assert(runtime.select(selected, target, "Graphite").ok)
assert(scope.baseId == original and preferences["scope-1"].variant == target)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "scp_custom_graphite")
assert(previewHousing.meshAppearance.value == "scp_custom_graphite")
assert(decal.calls == 0 and misleading.calls == 0 and nonMesh.calls == 0)
runtime.tick(0.25)
assert(housing.calls == 1 and previewHousing.calls == 1)
runtime.install_icon_hook()
local tile = { itemData = { ID = "scope-1", IconPath = "vanilla" } }
iconHook(tile)
assert(tile.itemData.IconPath == "scope_icon")
local otherTile = { itemData = { ID = "scope-2", IconPath = "vanilla" } }
iconHook(otherTile)
assert(otherTile.itemData.IconPath == "vanilla")
assert(runtime.select(selected, "Items.SCP_w_att_scope_long_01__scp_custom_graphite").ok == false)
assert(not runtime.select(selected, "Items.Preset_Nue_Default").ok)
assert(not runtime.select(selected, "Items.SCP_w_att_scope_short_01_other__military1").ok)
scope.baseId = "Items.SCP_w_att_scope_short_01__default"
assert(not runtime.select(selected, military).ok)
scope.baseId = original
pack = false
assert(runtime.select(selected, target).ok == false)
pack = true
recordExists = false
housing.meshAppearance = CName.new("default")
runtime.tick(0.25)
assert(housing.calls == 1)
recordExists = true
-- Stock finishes work without the optional pack, even without an icon.
pack, iconExists = false, false
assert(runtime.select(selected, military).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "military1")
assert(previewHousing.meshAppearance.value == "military1")
tile.itemData.IconPath = "vanilla"
iconHook(tile)
assert(tile.itemData.IconPath == "vanilla")
assert(runtime.select(selected, neon).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "neon1")
assert(runtime.select(selected, default).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "default")
assert(state:HasPreferences() and preferences["scope-1"].look == "default")
assert(decal.calls == 0 and scope.baseId == original)
assert(not runtime.select(selected, target).ok)
pack, iconExists = true, true
assert(runtime.select(selected, target).ok)
assert(runtime.forget("gun-1"))
assert(not state:HasPreferences())
-- Reproduce the actual CET dumps for short_06 and long_01. Several names
-- pass the old heuristic, but only the actual housing hash is eligible.
local function test_housing(model, hash, otherHashes)
  scope.baseId = "Items.w_att_scope_" .. model .. "_Generated"
  local primary = component("w_att__scope_" .. model .. "_01", hash .. "ULL")
  local duplicate = component("different_assembly_name", hash .. "ULL")
  local unrelated = {}
  for i, other in ipairs(otherHashes) do
    unrelated[i] = component("w_att__scope_" .. model .. "_" .. i, other .. "ULL")
  end
  local originalComponents = { (table.unpack or unpack)(components) }
  for i = #components, 1, -1 do components[i] = nil end
  components[1], components[2] = primary, duplicate
  for _, c in ipairs(unrelated) do table.insert(components, c) end
  assert(runtime.select(selected, "Items.SCP_w_att_scope_" .. model .. "__military1").ok)
  runtime.tick(0.25)
  assert(primary.meshAppearance.value == "military1")
  assert(duplicate.meshAppearance.value == "military1")
  for _, c in ipairs(unrelated) do assert(c.calls == 0) end
  runtime.tick(0.25)
  assert(primary.calls == 1 and duplicate.calls == 1)
  assert(runtime.forget("gun-1"))
  for i = #components, 1, -1 do components[i] = nil end
  for _, c in ipairs(originalComponents) do table.insert(components, c) end
  scope.baseId = original
end
test_housing("short_06", "121931447557850563",
  { "14887274667267731054", "3605416672788537020", "16731390419434827564" })
test_housing("long_01", "10919310306352735283",
  { "11830337265034869978", "456711105873981372", "12196433729613526385", "2512694440877534364" })

-- Exercise the public picker entry point. The legacy swap backend must never
-- be called, even for an unknown look, a missing backend, or a stale gun key.
local uiPath = os.getenv("SCP_INVENTORY_MODULE")
  or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/inventory_ui.lua"
utils.is_valid_item_id = function() return true end
utils.has_tag = function() return true end
utils.base_id_from_item_id = function() return "Items.Preset_Nue_Default" end
utils.get_display_name = function() return "Nue" end
utils.push = table.insert
weaponData.get_model_for_base_id = function() return nil end
weaponData.classify_weapon = function() return true end
weaponData.is_crafted_weapon = function() return false end
weaponData.get_current_variant_id = function() return nil end
swapEngine.get_context = function() return { player = player, ts = ts } end
swapEngine.get_equipped_weapon_slots = function() return {} end
swapEngine.get_inventory_items = function()
  return { { GetID = function() return "gun-1" end } }
end
swapEngine.perform_scope_swap = function() error("Legacy scope swap called") end
local refreshes = 0
Game.GetScriptableServiceContainer = function()
  return { GetService = function()
    return { NotifySwapFinished = function() refreshes = refreshes + 1 end }
  end }
end
local ui = dofile(uiPath)(utils, weaponData, swapEngine)
ui.scopeTransmog = runtime
ui.swap_scope_native("gun-1", "Items.Preset_Nue_Default", military, "Military 1")
assert(preferences["scope-1"].look == "military1" and refreshes == 1)
ui.swap_scope_native("stale-key", "Items.Preset_Nue_Default", neon, "Neon 1")
assert(preferences["scope-1"].look == "military1" and refreshes == 1)
ui.swap_scope_native("gun-1", "Items.Preset_Nue_Default", "bad-record", "Unknown")
assert(preferences["scope-1"].look == "military1" and refreshes == 1)
ui.scopeTransmog = nil
ui.swap_scope_native("gun-1", "Items.Preset_Nue_Default", neon, "Neon 1")
assert(preferences["scope-1"].look == "military1" and refreshes == 1)
print("Runtime scope transmog tests passed")
