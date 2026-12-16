-- Run from repository root: lua tools/test_weapon_appearance_resolver.lua
local Resolver = dofile(os.getenv("SCP_WEAPON_RESOLVER_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_appearance_resolver.lua")
local hooks, saved = {}, {}
local function comp(name, hash, look)
  return { GetName = function() return name end, mesh = {hash = hash}, meshAppearance = look }
end
local entity = {
  IsAttached = function() return true end,
  GetComponents = function() return {
    comp("custom_model", "999ULL", "custom_finish"),
    comp("custom_model", "999ULL", "custom_finish"),
    comp("conflict", "333ULL", "old"), comp("conflict", "333ULL", "default"),
    comp("w_att_scope", "444ULL", "neon1"), comp("AppearanceProxyMesh", "555ULL", "default"),
  } end,
}
local menu, armed, attached, controller, immediateClose = true, false, true, nil, true
local opened, cleared, closed, disarmed = 0, 0, 0, 0
local probe = {
  Arm = function() armed = true; return true end,
  Count = function() return attached and 1 or 0 end,
  At = function() return entity end,
  Disarm = function() armed = false; disarmed = disarmed + 1 end,
}
local state = {
  ResolvedMap = function(_, id) return saved[id] or "" end,
  StoreResolvedMap = function(_, id, blob) saved[id] = blob; return true end,
}
local host = { ShowGameNotification = function(_, data)
  opened = opened + 1
  assert(armed and not data.useCursor and not data.isBlocking)
  controller = { data = data, GetRootWidget = function(self) return { SetVisible = function(_, value) self.visible = value end, SetOpacity = function(_, value) self.opacity = value end } end,
    DisableCamera = function(self) self.camera = false end,
    ClearPreview = function() cleared = cleared + 1 end }
  hooks.init(controller)
  local token = { TriggerCallback = function(_, payload)
    assert(payload == nil)
    closed = closed + 1
    if immediateClose then hooks.uninit(controller) end
  end }
  data.token = token
  return token
end }
Game = {
  GetPlayer = function() return {} end,
  GetAllBlackboardDefs = function() return { UI_System = { IsInMenu = "menu" } } end,
  GetBlackboardSystem = function() return { Get = function() return {GetBool = function() return menu end} end } end,
  GetScriptableServiceContainer = function() return {GetService = function() return probe end} end,
  GetScriptableSystemsContainer = function() return {Get = function() return state end} end,
}
SCPSelectionService = { Get = function() return { GetItemModeController = function() return host end } end }
CName = { new = function(s) return s end }; TweakDBID = CName
ItemID = { FromTDBID = function(s) return s end }
TweakDB = { GetRecord = function() return {} end }
NewObject = function() return {} end
ObserveAfter = function(_, _, cb) hooks.init = cb end
ObserveBefore = function(_, _, cb) hooks.uninit = cb end
local r = Resolver.new()
local realCollect = collectgarbage
local closeOnCollect = false
collectgarbage = function(mode)
  assert(mode == "collect")
  assert(not r.active)
  if r.closing then
    assert(not r.closing.token and not r.closing.controller and not r.closing.data and not r.closing.probe)
    if closeOnCollect then hooks.uninit(controller) end
  end
  return realCollect(mode)
end
r.install_hooks()
r.request("variant1")
r.tick(0.25)
assert(opened == 0)
assert(r.enable(true))
r.tick(0.25)
assert(opened == 1 and controller.visible == false and controller.opacity == 0 and controller.camera == false)
controller.visible, controller.opacity = true, 1
r.hide_worker()
assert(controller.visible == false and controller.opacity == 0)
r.tick(0.25); assert(not saved.variant1)
r.tick(0.25)
assert(saved.variant1 and not armed and cleared == 1 and closed == 1 and disarmed == 1)
local map = r.get("variant1")
assert(map["custom_model\t999"] == "custom_finish" and next(map, "custom_model\t999") == nil)
r.request("variant1"); r.tick(0.25); assert(opened == 1)
hooks.init({data = {itemName = "normal player preview"}})
-- Interrupt an unfinished resolution by closing inventory.
attached = false
r.request("variant2"); r.tick(0.25); menu = false; r.tick(0.25)
assert(not saved.variant2 and not armed and closed == 2)
-- Native closure may depend on dropping all Lua references and collecting.
menu, attached, immediateClose, closeOnCollect = true, true, false, true
r.request("variantGC")
r.tick(0.25); r.tick(0.25); r.tick(0.25)
assert(saved.variantGC and r.closing.closed and not armed)
r.tick(0.25); assert(not r.closing)
closeOnCollect = false
-- A notification that never signals closure must prevent later jobs.
menu, attached, immediateClose = true, true, false
r.request("variant3"); r.request("variant4")
r.tick(0.25); r.tick(0.25); r.tick(0.25)
assert(saved.variant3 and opened == 4 and not armed)
r.tick(3.1); r.tick(0.25)
assert(opened == 4 and not saved.variant4)
assert(not r.enable(true))
r.shutdown()
print("Weapon appearance resolver tests passed")
