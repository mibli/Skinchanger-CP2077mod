-- Run from repository root: lua tools/test_scope_transmog.lua
local base = "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/"
local modulePath = os.getenv("SCP_RUNTIME_MODULE") or base .. "shaker/scope_transmog.lua"
local target = "Items.SSS_w_att_scope_short_01__sss_custom_matte_black"
local military = "Items.SCP_w_att_scope_short_01__military1"
local neon = "Items.SCP_w_att_scope_short_01__neon1"
local default = "Items.SCP_w_att_scope_short_01__default"
local original = "Items.w_att_scope_short_01_Generated"
local pack, recordExists, inMenu = true, true, true
local preferences = {}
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
}
ModArchiveExists = function(name) return name == "SSS_CustomScopes.archive" and pack end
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
local runtime = dofile(modulePath)(utils, weaponData, swapEngine, nil,
  dofile(base .. "lib/ironfixer.lua"), dofile(base .. "lib/scope_appearance.lua"))
local selected = { itemID = "gun-1" }

assert(runtime.select(selected, target, "Matte Black").ok)
assert(scope.baseId == original and preferences["scope-1"].variant == target)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "sss_custom_matte_black")
assert(previewHousing.meshAppearance.value == "sss_custom_matte_black")
assert(decal.calls == 0 and misleading.calls == 0 and nonMesh.calls == 0)
runtime.tick(0.25)
assert(housing.calls == 1 and previewHousing.calls == 1)
assert(runtime.select(selected, "Items.SSS_w_att_scope_long_01__sss_custom_matte_black").ok == false)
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
-- Stock finishes work without the optional pack.
pack = false
assert(runtime.select(selected, military).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "military1")
assert(previewHousing.meshAppearance.value == "military1")
assert(runtime.select(selected, neon).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "neon1")
assert(runtime.select(selected, default).ok)
runtime.tick(0.25)
assert(housing.meshAppearance.value == "default")
assert(state:HasPreferences() and preferences["scope-1"].look == "default")
assert(decal.calls == 0 and scope.baseId == original)
assert(not runtime.select(selected, target).ok)
pack = true
assert(runtime.select(selected, target).ok)
assert(runtime.forget("gun-1"))
assert(not state:HasPreferences())
-- Reproduce the actual CET dumps for short_06 and long_01. Several names
-- pass the old heuristic, but only the actual housing hash is eligible.
local function test_housing(model, hash, otherHashes, tag, expected)
  tag = tag or "military1"
  expected = expected or tag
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
  assert(runtime.select(selected, "Items.SCP_w_att_scope_" .. model .. "__" .. tag).ok)
  runtime.tick(0.25)
  assert(primary.meshAppearance.value == expected)
  assert(duplicate.meshAppearance.value == expected)
  assert(preferences["scope-1"].look == tag)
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
for _, prefix in ipairs({"military", "neon", "pimp"}) do
  for i = 1, 2 do
    test_housing("short_02", "14019526922557570611", { "1108159667608352474" }, prefix .. i, prefix .. "_" .. i)
  end
end
test_housing("short_03", "10683171639424709979", {}, "frank", "Frank_Kenshin")

-- Exercise the public picker entry point. The legacy swap backend must never
-- be called, even for an unknown look, a missing backend, or a stale gun key.
-- Isolation build deliberately does not load the old picker or swap engine.
assert(runtime.select(selected,military).ok)
assert(runtime.select(selected,"Items.SSS_w_att_scope_short_01__scp_custom_graphite").ok)
assert(runtime.select(selected,"original").ok)
assert(not state:HasPreferences())
print("Runtime scope transmog tests passed")

