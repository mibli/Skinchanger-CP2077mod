-- Run from repository root: lua tools/test_scope_transmog.lua
local modulePath = os.getenv("SCP_RUNTIME_MODULE")
  or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/scope_transmog.lua"
local target = "Items.SCP_w_att_scope_short_01__scp_custom_graphite"
local original = "Items.w_att_scope_short_01_Generated"
local pack, recordExists, inMenu = true, true, true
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
  GetFlat = function() return "scope_icon" end,
}
ModArchiveExists = function() return pack end
ObserveBefore = function(class, method, callback)
  assert(class == "InventoryItemDisplayController" and method == "UpdateIcon")
  iconHook = callback
end

local function component(name)
  return {
    meshAppearance = CName.new("default"), calls = 0,
    GetName = function() return CName.new(name) end,
    ChangeAppearance = function(self, look)
      self.meshAppearance = look
      self.calls = self.calls + 1
      return true
    end,
  }
end

local housing = component("w_att__scope_short_01_015017")
local decal = component("w_att__scope_short_01_01_decals_d7337")
local previewHousing = component("w_att__scope_short_01_015017")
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
local weapon = entity("gun-1", scope, { housing, decal })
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
assert(decal.calls == 0)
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
assert(runtime.select(selected, "Items.SCP_w_att_scope_short_01__pimp1") == nil)
pack = false
assert(runtime.select(selected, target).ok == false)
pack = true
recordExists = false
housing.meshAppearance = CName.new("default")
runtime.tick(0.25)
assert(housing.calls == 1)
recordExists = true
assert(runtime.select(selected, "Items.SCP_w_att_scope_short_01__default").ok)
assert(not state:HasPreferences())
assert(runtime.select(selected, target).ok)
assert(runtime.forget("gun-1"))
assert(not state:HasPreferences())
print("Runtime scope transmog tests passed")
